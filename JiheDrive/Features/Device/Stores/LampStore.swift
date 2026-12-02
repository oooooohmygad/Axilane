import Foundation

/// 速牛灯具数据源：按传输通道组帧（标准 5A A5 / UQ / 紧凑）。
/// 仅保留通用 RGB 调试：颜色（80）/ 亮度（81）/ 模式速度（82）/ 灯效模式（85）。
/// 产品与模式库来自速调试目录（LampCatalog + LampModeLibrary），每产品不同。
@MainActor
final class LampStore: ObservableObject {
    @Published private(set) var transport: LampTransport?
    /// 产品目录识别出的产品名（如「极核AE4/5前位置灯二代」），未命中为 nil
    @Published private(set) var catalogProductName: String?
    /// 目录产品 ID（模式库按此取该产品的模式列表）
    @Published private(set) var catalogProductId: Int?
    /// 该产品的模式库列表（每产品不同）
    @Published private(set) var libraryModes: [LampLibraryMode] = []
    @Published private(set) var lastError = ""
    @Published private(set) var logs: [String] = []
    @Published var customCommandHex = ""
    // MARK: 设备回显状态（从灯具回包 TLV 解析；未上报时为 nil）
    /// 设备回报的 RGB 颜色
    @Published private(set) var deviceColor: LampRGBState?
    /// 设备回报的亮度（0–255）
    @Published private(set) var deviceBrightness: Int?
    /// 设备回报的模式速度（0–255）
    @Published private(set) var deviceSpeed: Int?
    /// 设备回报的当前灯效模式号（1–106）
    @Published private(set) var deviceMode: Int?
    /// 最近一次下发被设备确认的命令（回显"已生效"徽标用）
    @Published private(set) var lastAckedCommand: UInt8?
    /// 回显来源：nil=无 / "设备回报" / "上次下发（本地记忆）"
    @Published private(set) var echoSource: String?

    private let decoder = LampFrameDecoder()
    private weak var ble: DeviceBLEManager?
    private var serial: UInt16 = 0
    /// 回执等待锁：上一条指令未完成前不再下发
    private var commandBusy = false

    func attach(_ ble: DeviceBLEManager) {
        self.ble = ble
        transport = ble.connectedDevice(for: .lamp)?.lampTransport ?? LampTransport.detect(name: ble.connectedDevice(for: .lamp)?.name ?? "")
        // 产品识别（速调试同款目录机制）：最长前缀匹配 → 产品名 + 产品 ID
        if let name = ble.connectedDevice(for: .lamp)?.name, let matched = LampCatalog.match(for: name) {
            catalogProductName = matched.productName
            catalogProductId = matched.productId
            libraryModes = LampModeLibrary.modes(for: matched.productId)
            appendLog("已按产品目录识别：\(matched.productName)（模式 \(libraryModes.count) 个）")
        } else {
            catalogProductName = nil
            catalogProductId = nil
            libraryModes = []
        }
        serial = 0
        commandBusy = false
        restoreEchoCache()
        ble.registerDataHandler("lamp") { [weak self] data in
            Task { @MainActor in self?.feed(data) }
        }
        appendLog("灯具通道：\(transport?.title ?? "未识别")")
    }

    func deactivate() {
        ble?.unregisterDataHandler("lamp")
    }

    /// 清空缓存数据（日志/错误），不动产品识别结果
    func clearCache() {
        logs = []
        lastError = ""
        commandBusy = false
    }

    // MARK: - 组帧下发

    private func send(parent: UInt8, command: UInt8, payload: [UInt8], genericMapped: Bool = false, label: String, channel: Int? = nil) async {
        guard let ble, ble.isConnected(.lamp) else { return }
        guard let transport else {
            lastError = "未识别灯具通道，请在扫描列表手动按灯具打开"
            return
        }
        // 上一条还在等写回执时短暂等待（最长 1.2s）而不是直接拒绝——
        // 直接拒绝会让滑块/模式「有时能调有时不能调」
        if commandBusy {
            let deadline = Date().addingTimeInterval(1.2)
            while commandBusy && Date() < deadline {
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
            guard !commandBusy else {
                lastError = "设备未就绪，请稍后操作"
                return
            }
        }
        serial &+= 1
        let frame: Data
        switch transport {
        case .uq:
            // UQ：有通道时命令码置 01，载荷变 [通道, 事件命令, 数据长度, 数据…]
            let wire = genericMapped ? (LampProtocol.genericCommand(command, transport: transport) ?? command) : command
            frame = LampProtocol.uqFrame(
                command: wire,
                payload: payload,
                serial: serial,
                channel: channel.map { [UInt8(max(0, min(255, $0)))] }
            )
        case .compact:
            guard let wire = genericMapped ? LampProtocol.genericCommand(command, transport: transport) : command else {
                lastError = "该设备尚未适配此功能"
                return
            }
            frame = LampProtocol.compactFrame(command: wire, payload: payload)
        default:
            // 标准帧：通道以分区 TLV（command 01）附加在控制 TLV 之前
            let wire = genericMapped ? (LampProtocol.genericCommand(command, transport: transport) ?? command) : command
            frame = LampProtocol.frame(
                parent: parent,
                command: wire,
                payload: payload,
                serial: serial,
                partition: channel.map { [UInt8(max(0, min(255, $0)))] }
            )
        }
        commandBusy = true
        defer { commandBusy = false }
        do {
            // 带响应写入：无响应写在部分灯具上会静默丢帧，
            // 造成「有时可调有时不可调」；失败再重试一次
            do {
                try await ble.write(frame, kind: .lamp, useResponse: true)
            } catch {
                try await ble.write(frame, kind: .lamp, useResponse: true)
            }
            appendLog("\(label)：\(frame.hexString)")
            lastError = ""
        } catch {
            lastError = error.localizedDescription
            appendLog("发送失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 对外操作

    /// RGB 颜色（通用命令 80）
    func setColor(red: Int, green: Int, blue: Int) async {
        let payload = [UInt8(max(0, min(255, red))), UInt8(max(0, min(255, green))), UInt8(max(0, min(255, blue)))]
        await send(parent: 2, command: LampProtocol.GenericCommand.rgbColor,
                   payload: payload, genericMapped: true, label: "设置 RGB 颜色")
        recordLocalEcho(command: LampProtocol.GenericCommand.rgbColor, payload: payload)
    }

    /// 通用控制：亮度（81）/ 模式速度（82）
    func setGeneric(_ command: UInt8, value: Int) async {
        let payload = [UInt8(max(0, min(255, value)))]
        await send(parent: 2, command: command, payload: payload, genericMapped: true,
                   label: command == LampProtocol.GenericCommand.brightness ? "设置灯光亮度" : "设置模式速度")
        recordLocalEcho(command: command, payload: payload)
    }

    /// 灯效模式选择（原命令 85 → 普通协议 08 / 紧凑 93）。
    /// - Parameter channel: 行车 0 / 开机 1 / 转向 2 / 急刹 3，按分区帧下发
    func setMode(_ mode: Int, channel: Int? = nil) async {
        let payload = [UInt8(max(1, min(0x6A, mode)))]
        await send(parent: 2, command: LampProtocol.GenericCommand.mode,
                   payload: payload, genericMapped: true, label: "设置灯效模式", channel: channel)
        recordLocalEcho(command: LampProtocol.GenericCommand.mode, payload: payload)
    }

    /// 应用模式库中的一条模式（每产品独立数据）：模式号走通用命令，
    /// 分组映射到通道 TLV（开机/转向/急刹）。UQ 通道的行车组直发命令——
    /// UQ 实测分区帧（wireCommand 01）灯具不响应，而直发命令帧与
    /// 颜色/亮度同构（已验证可用），行车又是默认通道；其他通道保持分区帧。
    func applyLibraryMode(_ mode: LampLibraryMode) async {
        guard let number = mode.number, number > 0, number <= 0x6A else {
            lastError = "模式号 \(mode.no) 超出设备支持范围（1–106）"
            return
        }
        let channel = mode.channel
        let wireChannel: Int?
        if transport == .uq, channel == .driving {
            wireChannel = nil
        } else {
            wireChannel = channel?.rawValue
        }
        await setMode(number, channel: wireChannel)
    }

    /// 调试面板：按当前通道组帧发送任意 HEX 载荷
    func sendCustom(parent: UInt8, command: UInt8, payload: [UInt8]) async {
        await send(parent: parent, command: command, payload: payload, label: "自定义指令")
    }

    // MARK: - 回包处理

    private func feed(_ data: Data) {
        for frame in decoder.feed(data) {
            switch frame.kind {
            case .standard(_, let serial, let fields):
                appendLog("回包 serial=\(serial)：\(fields.map { "0x\(String(format: "%02X", $0.command))(\($0.data.count)B)" }.joined(separator: " "))")
                for field in fields { applyEcho(command: field.command, data: field.data) }
            case .compact(let command, let payload):
                appendLog("紧凑回包 0x\(String(format: "%02X", command))：\(payload.map { String(format: "%02X", $0) }.joined())")
                applyEcho(command: command, data: payload)
            }
        }
    }

    /// 回包 TLV → 设备状态回显：颜色(02)/亮度(03)/速度(04)/模式(08 或原命令 85)
    private func applyEcho(command: UInt8, data: [UInt8]) {
        switch command {
        case 0x02, 0x80 where data.count >= 3:
            if data.count >= 3 {
                deviceColor = LampRGBState(r: Int(data[0]), g: Int(data[1]), b: Int(data[2]))
                lastAckedCommand = command
                echoSource = "设备回报"
                persistEcho()
            }
        case 0x03, 0x81 where data.count >= 1:
            if data.count >= 1 {
                deviceBrightness = Int(data[0])
                lastAckedCommand = command
                echoSource = "设备回报"
                persistEcho()
            }
        case 0x04, 0x82 where data.count >= 1:
            if data.count >= 1 {
                deviceSpeed = Int(data[0])
                lastAckedCommand = command
                echoSource = "设备回报"
                persistEcho()
            }
        case 0x08, 0x85 where data.count >= 1:
            if data.count >= 1 {
                deviceMode = Int(data[0])
                lastAckedCommand = command
                echoSource = "设备回报"
                persistEcho()
            }
        default:
            break
        }
    }

    // MARK: - 本地回显记忆
    // 灯具协议没有已知的"读取当前设置"命令（参考实现也只有设置回包），
    // 回显按两级兜底：设备回报 > 本地记忆（上次下发值，重进详情页时恢复）。

    private struct LampEchoCache: Codable {
        var r: Int
        var g: Int
        var b: Int
        var brightness: Int
        var speed: Int
        var mode: Int
    }

    private var echoCacheKey: String {
        let name = ble?.connectedDevice(for: .lamp)?.name ?? "unknown"
        return "device.lamp.echo.\(name)"
    }

    /// 下发成功后乐观更新回显（设备不回包时也有值可显示）
    private func recordLocalEcho(command: UInt8, payload: [UInt8]) {
        guard lastError.isEmpty else { return }
        switch command {
        case LampProtocol.GenericCommand.rgbColor where payload.count >= 3:
            deviceColor = LampRGBState(r: Int(payload[0]), g: Int(payload[1]), b: Int(payload[2]))
        case LampProtocol.GenericCommand.brightness where payload.count >= 1:
            deviceBrightness = Int(payload[0])
        case LampProtocol.GenericCommand.modeSpeed where payload.count >= 1:
            deviceSpeed = Int(payload[0])
        case LampProtocol.GenericCommand.mode where payload.count >= 1:
            deviceMode = Int(payload[0])
        default:
            return
        }
        echoSource = "上次下发（本地记忆）"
        persistEcho()
    }

    private func persistEcho() {
        guard let color = deviceColor else { return }
        let cache = LampEchoCache(r: color.r, g: color.g, b: color.b,
                                  brightness: deviceBrightness ?? 0,
                                  speed: deviceSpeed ?? 0,
                                  mode: deviceMode ?? 0)
        if let data = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(data, forKey: echoCacheKey)
        }
    }

    private func restoreEchoCache() {
        guard let data = UserDefaults.standard.data(forKey: echoCacheKey),
              let cache = try? JSONDecoder().decode(LampEchoCache.self, from: data) else { return }
        deviceColor = LampRGBState(r: cache.r, g: cache.g, b: cache.b)
        if cache.brightness > 0 { deviceBrightness = cache.brightness }
        if cache.speed > 0 { deviceSpeed = cache.speed }
        if cache.mode > 0 { deviceMode = cache.mode }
        echoSource = "上次下发（本地记忆）"
        appendLog("已恢复上次灯光设置（本地记忆）")
    }

    private func appendLog(_ text: String) {
        // 调试模式关闭时直接丢弃：高频日志的字符串格式化开销平时不发生
        guard DebugModeStore.isLoggingEnabled else { return }
        logs.append(text)
        if logs.count > 60 { logs.removeFirst(logs.count - 60) }
    }
}

// MARK: - 回显数据模型

/// 灯具 RGB 回显（结构体满足 onChange 的 Equatable 约束，元组不满足）
struct LampRGBState: Equatable {
    let r: Int
    let g: Int
    let b: Int

    var hexText: String { String(format: "%02X%02X%02X", r, g, b) }
}
