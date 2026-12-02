import Foundation

@MainActor
final class BMSStore: ObservableObject {
    /// 设备页与 CarPlay 叠画共用同一实例，避免双 handler / 双轮询。
    static let shared = BMSStore()

    @Published private(set) var realtime: BMSRealtime?
    @Published private(set) var brand: BMSBrand = .ant
    @Published private(set) var channel: BMSChannel = .ffe1
    @Published private(set) var channelStatus = "尚未检测"
    @Published private(set) var lastAck = ""
    @Published private(set) var isPolling = false
    @Published private(set) var logs: [String] = []
    /// 轮询间隔（秒），「我的 → 保护板设置 / 详情页设置」可改，持久化
    @Published var pollInterval: TimeInterval = devicePollInterval(
        key: "device.bms.pollInterval", default: 1.0
    ) {
        didSet {
            let next = setDevicePollInterval(pollInterval, key: "device.bms.pollInterval")
            if next != pollInterval { pollInterval = next }
        }
    }
    /// 读取长度：诊断帧默认 0xF5（245 字节）；帧调试四项均持久化（重装/重启不丢）
    @Published var readLength: UInt8 = {
        let stored = UserDefaults.standard.integer(forKey: "device.bms.readLength")
        return stored != 0 ? UInt8(clamping: stored) : 0xF5
    }() {
        didSet { UserDefaults.standard.set(UInt(readLength), forKey: "device.bms.readLength") }
    }
    @Published var customFuncHex = UserDefaults.standard.string(forKey: "device.bms.customFunc") ?? "01" {
        didSet { UserDefaults.standard.set(customFuncHex, forKey: "device.bms.customFunc") }
    }
    @Published var customAddressHex = UserDefaults.standard.string(forKey: "device.bms.customAddress") ?? "0000" {
        didSet { UserDefaults.standard.set(customAddressHex, forKey: "device.bms.customAddress") }
    }
    @Published var customDataHex = UserDefaults.standard.string(forKey: "device.bms.customData") ?? "" {
        didSet { UserDefaults.standard.set(customDataHex, forKey: "device.bms.customData") }
    }

    private let antDecoder = BMSFrameDecoder()
    private let yanyang = YanyangProtocol()
    private let jikong = JikongProtocol()
    private let jbd = JbdProtocol()
    private weak var ble: DeviceBLEManager?
    private let pollLoop = DevicePollLoop()
    private var realtimeTick = 0
    /// 投屏保活：CarPlay 叠画依赖持续轮询的数据；置位期间 stopPolling 不真正停
    private var castKeepAlive = false
    /// 原始通知日志节流：每条 BLE 通知都 appendLog 会把 @Published logs 打成高频变更，
    /// 投屏时 MirrorView/DeviceTabView 会跟着整页重算，主线程被拖死 → 画面卡顿掉帧。
    /// 改成每 5 秒一条摘要（带计数与最近一帧样本），排查「有回包但解析不出」依旧够用。
    private var notifyCount = 0
    private var lastNotifyLogAt = Date.distantPast
    /// 实时帧发布节流：设备可能不管轮询间隔地连续推 0x11。realtime 是 @Published，
    /// 每帧发布都会让投屏页/设备页整棵树重算，投屏期间必须压到 ~3Hz。
    private var lastRealtimeAt = Date.distantPast

    func attach(_ ble: DeviceBLEManager) {
        self.ble = ble
        channel = ble.bmsChannel
        // 按已连接设备名判定品牌
        if let name = ble.connectedDevice(for: .bms)?.name,
           let detected = BMSBrand.detect(name: name) {
            brand = detected
        } else if let stored = ble.connectedDevice(for: .bms)?.bmsBrand {
            brand = stored
        } else {
            brand = .ant
        }
        yanyang.reset()
        jikong.reset()
        jbd.reset()
        appendLog("保护板协议：\(brand.title)")
        ble.registerDataHandler("bms") { [weak self] data in
            Task { @MainActor in self?.feed(data) }
        }
    }

    func deactivate() {
        ble?.unregisterDataHandler("bms")
        pollLoop.stop()
        isPolling = false
    }

    func startPolling() {
        isPolling = true
        pollLoop.start(
            interval: { [weak self] in self?.pollInterval ?? 1.0 },
            bootstrap: { [weak self] in
                // 彦阳：启动时先探地址 / 协议标志
                guard let self, self.brand == .yanyang else { return }
                await self.bootstrapYanyang()
            },
            tick: { [weak self] in await self?.pollOnce() }
        )
    }

    func stopPolling() {
        // 投屏保活期间不真正停（用户切走设备页/锁屏时叠画数据不能冻结）
        guard !castKeepAlive else { return }
        pollLoop.stop()
        isPolling = false
    }

    /// CarPlay 投屏开关联动：开启时持续轮询喂叠画，关闭后交还设备页管理
    func setCastKeepAlive(_ on: Bool) {
        castKeepAlive = on
        if on {
            startPolling()
        } else {
            stopPolling()
        }
    }

    /// 清空缓存数据（实时帧/日志），不动用户设置（轮询间隔/通道）
    func clearCache() {
        realtime = nil
        lastAck = ""
        channelStatus = "尚未检测"
        logs = []
        realtimeTick = 0
        notifyCount = 0
        lastNotifyLogAt = Date.distantPast
    }

    private func bootstrapYanyang() async {
        guard let ble, ble.isConnected(.bms) else { return }
        do {
            try await ble.write(yanyang.requestSaAddress(), kind: .bms)
            try? await Task.sleep(nanoseconds: 120_000_000)
            try await ble.write(yanyang.requestProtoFlag(), kind: .bms)
            appendLog("彦阳：已发送地址/协议探测")
        } catch {
            appendLog("彦阳探测失败：\(error.localizedDescription)")
        }
    }

    private func pollOnce() async {
        guard let ble, ble.isConnected(.bms) else { return }
        switch brand {
        case .ant:
            // 通道探测帧，设备回 0x11 实时推送
            let frame = BMSProtocol.frame(funcCode: 0x01, address: 0x0000, readLength: readLength)
            do {
                try await ble.write(frame, kind: .bms)
            } catch {
                appendLog("读取失败：\(error.localizedDescription)")
            }
        case .yanyang:
            for req in yanyang.pollRequests() {
                guard !Task.isCancelled else { return }
                do {
                    try await ble.write(req, kind: .bms)
                    try? await Task.sleep(nanoseconds: 80_000_000)
                } catch {
                    appendLog("彦阳轮询失败：\(error.localizedDescription)")
                    break
                }
            }
        case .jikong:
            do {
                try await ble.write(jikong.pollRequest(), kind: .bms)
            } catch {
                appendLog("极空轮询失败：\(error.localizedDescription)")
            }
        case .jbd:
            do {
                try await ble.write(jbd.pollRequest(), kind: .bms)
            } catch {
                appendLog("嘉佰达轮询失败：\(error.localizedDescription)")
            }
        }
    }

    private func feed(_ data: Data) {
        // 原始通知日志：5 秒一条摘要（含计数 + 最近一帧样本），供「发送有、无回包」排查。
        // 不再逐条入库——每条都写会让 @Published logs 高频变更，投屏期间拖垮主线程。
        notifyCount += 1
        let now = Date()
        if now.timeIntervalSince(lastNotifyLogAt) >= 5 {
            lastNotifyLogAt = now
            appendLog("通知 ×\(notifyCount)，最近 \(data.count) 字节：\(data.hexString.prefix(64))")
            notifyCount = 0
        }
        switch brand {
        case .ant:
            for frame in antDecoder.feed(data) {
                switch frame.funcCode {
                case 0x11:
                    if var parsed = BMSProtocol.parseRealtime(frame.data) {
                        parsed.brand = .ant
                        publishRealtime(parsed)
                        realtimeTick += 1
                        if channelStatus != "实时通信正常" { channelStatus = "实时通信正常" }
                    }
                case 0x61:
                    lastAck = BMSProtocol.ackMessage(frame.data)
                    appendLog("控制应答：\(lastAck)")
                default:
                    appendLog("收到功能码 0x\(String(format: "%02X", frame.funcCode))，\(frame.data.count) 字节")
                }
            }
        case .yanyang:
            if let snap = yanyang.onNotify(data) {
                publishRealtime(snap)
                realtimeTick += 1
                if channelStatus != "实时通信正常" { channelStatus = "实时通信正常" }
            }
        case .jikong:
            if let snap = jikong.onNotify(data) {
                publishRealtime(snap)
                realtimeTick += 1
                if channelStatus != "实时通信正常" { channelStatus = "实时通信正常" }
            }
        case .jbd:
            if let snap = jbd.onNotify(data) {
                publishRealtime(snap)
                realtimeTick += 1
                if channelStatus != "实时通信正常" { channelStatus = "实时通信正常" }
            }
        }
    }

    /// 实时帧节流发布：首帧必须立刻上屏，之后 0.3 秒内只认最后一帧。
    private func publishRealtime(_ snap: BMSRealtime) {
        let now = Date()
        if realtime == nil || now.timeIntervalSince(lastRealtimeAt) >= 0.5 {
            lastRealtimeAt = now
            realtime = snap
        }
    }

    func diagnoseChannels() async {
        guard brand == .ant else {
            channelStatus = "彦阳固定 FFE1/FFE2，无需通道诊断"
            return
        }
        guard let ble, ble.isConnected(.bms) else {
            channelStatus = "请先连接设备"
            return
        }
        stopPolling()
        defer { startPolling() }

        for option in BMSChannel.allCases {
            channelStatus = "检测中：\(option.title)"
            do {
                try await ble.selectBMSChannel(option)
                let probe = BMSProtocol.frame(funcCode: 0x01, address: 0x0000, readLength: 0xF5)
                try await ble.write(probe, kind: .bms)
            } catch {
                appendLog("\(option.title) 探测失败：\(error.localizedDescription)")
                continue
            }
            if await waitForRealtime(seconds: 1.5) {
                channel = option
                channelStatus = "可用：\(option.title)"
                appendLog("通道诊断命中 \(option.title)")
                return
            }
            appendLog("\(option.title) 未收到实时数据")
        }
        channelStatus = "所有通道均无法通信"
    }

    private func waitForRealtime(seconds: Double) async -> Bool {
        let start = realtimeTick
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if realtimeTick > start { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    func sendCustomCommand() async {
        guard brand == .ant else {
            appendLog("自定义指令目前仅支持蚂蚁协议")
            return
        }
        guard let ble, ble.isConnected(.bms) else { return }
        guard let funcCode = Self.bytes(from: customFuncHex)?.first,
              let addressBytes = Self.bytes(from: customAddressHex),
              let dataBytes = Self.bytes(from: customDataHex) else {
            appendLog("十六进制格式不正确")
            return
        }
        let address: UInt16 = addressBytes.count >= 2
            ? UInt16(addressBytes[0]) | (UInt16(addressBytes[1]) << 8)
            : UInt16(addressBytes.first ?? 0)
        let frame = BMSProtocol.frame(funcCode: funcCode, address: address, data: dataBytes)
        do {
            try await ble.write(frame, kind: .bms)
            lastAck = "已发送，等待应答"
            appendLog("自定义指令：\(frame.hexString)")
        } catch {
            appendLog("发送失败：\(error.localizedDescription)")
        }
    }

    private static func bytes(from hex: String) -> [UInt8]? {
        let cleaned = hex.filter { !$0.isWhitespace }
        guard cleaned.count % 2 == 0 else { return nil }
        var result: [UInt8] = []
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let value = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            result.append(value)
            index = next
        }
        return result
    }

    private func appendLog(_ text: String) {
        // 调试模式关闭时直接丢弃：高频日志的字符串格式化开销平时不发生
        guard DebugModeStore.isLoggingEnabled else { return }
        logs.append(text)
        if logs.count > 60 { logs.removeFirst(logs.count - 60) }
    }
}
