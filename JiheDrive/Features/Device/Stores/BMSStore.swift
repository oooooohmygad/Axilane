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
    /// 轮询间隔（秒），详情页可改，持久化
    @Published var pollInterval: TimeInterval = devicePollInterval(
        key: "device.bms.pollInterval", default: 1.0
    ) {
        didSet {
            let next = setDevicePollInterval(pollInterval, key: "device.bms.pollInterval")
            if next != pollInterval { pollInterval = next }
        }
    }
    @Published var readLength: UInt8 = 0
    @Published var customFuncHex = "01"
    @Published var customAddressHex = "0000"
    @Published var customDataHex = ""

    private let antDecoder = BMSFrameDecoder()
    private let yanyang = YanyangProtocol()
    private weak var ble: DeviceBLEManager?
    private let pollLoop = DevicePollLoop()
    private var realtimeTick = 0

    func attach(_ ble: DeviceBLEManager) {
        self.ble = ble
        channel = ble.bmsChannel
        // 品牌：广播名识别 → 连接对象记忆 → 本地上次成功品牌，避免彦阳被回落成蚂蚁
        if let name = ble.connectedDevice(for: .bms)?.name,
           let detected = BMSBrand.detect(name: name) {
            brand = detected
        } else if let stored = ble.connectedDevice(for: .bms)?.bmsBrand {
            brand = stored
        } else if let raw = UserDefaults.standard.string(forKey: "device.bms.lastBrand"),
                  let remembered = BMSBrand(rawValue: raw) {
            brand = remembered
        } else {
            brand = .ant
        }
        if brand == .yanyang {
            UserDefaults.standard.set(brand.rawValue, forKey: "device.bms.lastBrand")
        }
        yanyang.reset()
        appendLog("保护板协议：\(brand.title)")
        ble.registerDataHandler("bms") { [weak self] data in
            Task { @MainActor in self?.feed(data) }
        }
    }

    func deactivate() {
        ble?.unregisterDataHandler("bms")
        stopPolling()
    }

    func startPolling() {
        pollLoop.start(
            interval: { [weak self] in self?.pollInterval ?? 1.0 },
            bootstrap: { [weak self] in
                guard let self, self.brand == .yanyang else { return }
                await self.bootstrapYanyang()
            },
            tick: { [weak self] in await self?.pollOnce() }
        )
        isPolling = true
    }

    func stopPolling() {
        pollLoop.stop()
        isPolling = false
    }

    /// 清空缓存数据（实时帧/日志），不动用户设置（轮询间隔/通道）
    func clearCache() {
        realtime = nil
        lastAck = ""
        channelStatus = "尚未检测"
        logs = []
        realtimeTick = 0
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
            let frame = BMSProtocol.frame(funcCode: 0x11, address: 0x0000, readLength: readLength)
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
        }
    }

    private func feed(_ data: Data) {
        switch brand {
        case .ant:
            for frame in antDecoder.feed(data) {
                switch frame.funcCode {
                case 0x11:
                    if var parsed = BMSProtocol.parseRealtime(frame.data) {
                        parsed.brand = .ant
                        realtime = parsed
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
                realtime = snap
                realtimeTick += 1
                if channelStatus != "实时通信正常" { channelStatus = "实时通信正常" }
            }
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
        guard DebugModeStore.isLoggingEnabled else { return }
        logs.append(text)
        if logs.count > 60 { logs.removeFirst(logs.count - 60) }
    }
}
