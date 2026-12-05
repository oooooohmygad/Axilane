import Foundation
import UIKit

/// 同机 CarPlay 引导会话：通过 CoreAccessories 直连传输跑 iAP2
/// （在线探测 → SYN → 配件认证 0xAA00-05 → 识别 0x1D00/1D02 →
/// CarPlay 可用 0x4300 → StartSession 0x4301），
/// iPhone 收到 0x4301 后会向本机 7000 端口发起 CarPlay RTSP 连接。
final class CPBootstrap {

    enum Stage: Equatable {
        case idle
        case transportReady
        case linkConnected
        case authenticated
        case identified
        case sessionRequested
        case controlConnected
        case failed(String)
        case finished(String)
    }

    var onStage: ((Stage) -> Void)?
    var onLog: ((String) -> Void)?

    private let transport = CPDirectAccessoryTransport()
    private var parser = CPIAP2.Parser()
    private var identity: CPAccessoryIdentity?
    private var configuration: CPInfo.Configuration?
    private var active = false
    private var linked = false
    private var authenticated = false
    private var identified = false
    private var requested = false
    private var controlConnected = false
    private var sequence: UInt8 = 0x10
    private var acknowledgement: UInt8 = 0
    private var session: UInt8 = 1
    private var lastPayloadSequence: UInt8?
    private var messageBytes = Data()
    private var workItems: [DispatchWorkItem] = []

    /// iPhone 打开 CarPlay 控制连接（由 CPReceiver 的 onControlConnected 转入）。
    func didConnectControl() {
        guard active else { return }
        controlConnected = true
        stage(.controlConnected)
        stage("CarPlay 控制连接已建立")
    }

    func start(configuration: CPInfo.Configuration, identity: CPAccessoryIdentity) {
        stop()
        self.configuration = configuration
        self.identity = identity
        active = true
        do {
            try transport.start(withIdentifier: configuration.deviceID, transportType: 2)
            // 关键：必须在 transport.start() 之后设置回调。start() 内部会先 stop()，
            // 而 stop() 末尾执行 onData = nil；若提前设置，回调会被清空，iOS 回来的
            // iAP2 数据全部丢弃，握手停在「已创建配件端点」——stop 时不清 onData。
            transport.onData = { [weak self] data in self?.receive(data) }
            stage(.transportReady)
            stage("已创建本机配件端点（Wi-Fi 直连），正在建立 iAP2")
            try transport.send(CPIAP2.presence)
            stage("已发送 iAP2 在线探测（\(CPIAP2.presence.count) 字节），等待 iOS 响应")
            let syn = CPIAP2.Packet(control: 0x80, sequence: sequence, acknowledgement: 0, session: 0,
                payload: Data([1, 5, 8, 0, 7, 0xd0, 0, 0xfa, 3, 3, 1, 0, 1]))
            schedule(after: 0.1) { [weak self] in
                guard let self, self.active else { return }
                do {
                    let bytes = try syn.encoded()
                    try self.transport.send(bytes)
                    self.stage("已发送 iAP2 SYN（\(bytes.count) 字节）")
                } catch {
                    self.finish("iAP2 SYN 写入失败：\(error.localizedDescription)")
                }
            }
            schedule(after: 20) { [weak self] in
                guard let self, self.active, !self.requested else { return }
                self.finish("会话启动超时（链路=\(self.linked)，认证=\(self.authenticated)，识别=\(self.identified)）")
            }
            schedule(after: 45) { [weak self] in
                guard let self, self.active, !self.controlConnected else { return }
                self.finish("未收到 CarPlay 控制连接，请检查 Wi-Fi 名称与密码后重试")
            }
        } catch {
            finish("本机配件传输失败：\(error.localizedDescription)")
        }
    }

    func stop() {
        active = false
        workItems.forEach { $0.cancel() }
        workItems.removeAll()
        transport.stop()
        transport.onData = nil
        parser = CPIAP2.Parser()
        identity = nil
        configuration = nil
        messageBytes = Data()
        sequence = 0x10
        acknowledgement = 0
        session = 1
        lastPayloadSequence = nil
        linked = false
        authenticated = false
        identified = false
        requested = false
        controlConnected = false
    }

    private func schedule(after seconds: TimeInterval, _ block: @escaping () -> Void) {
        let item = DispatchWorkItem(block: block)
        workItems.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func stage(_ text: String) {
        DispatchQueue.main.async { [weak self] in self?.onLog?(text) }
    }

    private func stage(_ value: Stage) {
        DispatchQueue.main.async { [weak self] in self?.onStage?(value) }
    }

    private func finish(_ message: String) {
        stage(message)
        stop()
        DispatchQueue.main.async { [weak self] in self?.onStage?(.finished(message)) }
    }

    // MARK: - iAP2 收包处理

    private func receive(_ data: Data) {
        guard active else { return }
        stage("收到本机 iAP2 数据（\(data.count) 字节）")
        if data.count <= 16 { stage("iAP2 小包 hex：\(data.hexString)") }
        do {
            for event in try parser.append(data) {
                switch event {
                case .presence:
                    stage("本机 iOS 服务已响应 iAP2 在线探测")
                case .packet(let packet):
                    acknowledgement = packet.sequence
                    if packet.control & 0x20 != 0 {
                        throw CPError.rejected("iOS 重置了 iAP2 链路")
                    }
                    if packet.control & 0x80 != 0 {
                        guard packet.payload.count >= 13 else { throw CPError.malformed("iAP2 SYN 长度不足") }
                        session = packet.payload[packet.payload.startIndex + 10]
                        linked = true
                        try ack()
                        stage(.linkConnected)
                        stage("本机 iAP2 链路已连接，等待配件认证")
                        continue
                    }
                    guard linked, packet.session == session, !packet.payload.isEmpty else { continue }
                    try ack()
                    if lastPayloadSequence == packet.sequence { continue }
                    lastPayloadSequence = packet.sequence
                    guard messageBytes.count + packet.payload.count <= 65535 else {
                        throw CPError.limitExceeded("iAP2 控制消息重组")
                    }
                    messageBytes.append(packet.payload)
                    while messageBytes.count >= 6 {
                        let count = Int(messageBytes[messageBytes.startIndex + 2]) * 256
                            + Int(messageBytes[messageBytes.startIndex + 3])
                        guard count >= 6 else { throw CPError.malformed("控制消息长度") }
                        guard messageBytes.count >= count else { break }
                        let message = try CPIAP2.Message.parse(Data(messageBytes.prefix(count)))
                        messageBytes = Data(messageBytes.dropFirst(count))
                        try handle(message)
                        if !active { return }
                    }
                }
            }
        } catch {
            finish("本机配件会话失败：\(error.localizedDescription)")
        }
    }

    private func ack() throws {
        try transport.send(CPIAP2.Packet(control: 0x40, sequence: sequence,
                                         acknowledgement: acknowledgement, session: 0,
                                         payload: Data()).encoded())
    }

    private func send(_ message: CPIAP2.Message) throws {
        sequence &+= 1
        try transport.send(CPIAP2.Packet(control: 0x40, sequence: sequence,
                                         acknowledgement: acknowledgement, session: session,
                                         payload: message.encoded()).encoded())
        stage(String(format: "发送 iAP2 消息 0x%04X", message.id))
    }

    private func handle(_ message: CPIAP2.Message) throws {
        guard let identity, let configuration else { return }
        switch message.id {
        case 0xaa00:
            try send(CPIAP2.Message(id: 0xaa01,
                parameters: [CPIAP2.Parameter(id: 0, value: identity.certificateChain)]))
        case 0xaa02:
            guard let challenge = message.parameters.first(where: { $0.id == 0 })?.value else {
                throw CPError.malformed("缺少认证挑战")
            }
            try send(CPIAP2.Message(id: 0xaa03,
                parameters: [CPIAP2.Parameter(id: 0, value: try identity.sign(challenge: challenge))]))
        case 0xaa04:
            finish("iOS 拒绝了配件认证（0xAA04）——身份证书可能无效")
        case 0xaa05:
            authenticated = true
            stage(.authenticated)
            stage("iOS 已接受配件认证")
        case 0x1d00:
            try send(CPIAP2.identification(name: configuration.name, deviceID: configuration.deviceID))
        case 0x1d02:
            identified = true
            stage(.identified)
            stage("iOS 已接受配件识别，等待 CarPlay 可用通知")
        case 0x1d03:
            let rejected = message.parameters.map {
                String(format: "%04X:%@", $0.id,
                       $0.value.prefix(32).map { String(format: "%02X", $0) }.joined())
            }.joined(separator: ",")
            finish("iOS 拒绝了配件识别（0x1D03）：\(rejected)")
        case 0x4300:
            guard authenticated, identified else {
                throw CPError.malformed("认证或识别完成前收到 CarPlay 可用通知")
            }
            for group in message.parameters {
                let nested = try CPIAP2.Parameter.parse(group.value)
                let summary = nested.map { item in
                    let hex = item.value.prefix(8).map { String(format: "%02X", $0) }.joined()
                    return "\(item.id)=\(hex)"
                }.joined(separator: " ")
                stage("CarPlay 可用传输 \(group.id)：\(summary)")
            }
            if controlConnected || requested { return }
            let lan = configuration.address
            // 192.168.0 / 192.168.49 是极核仪表热点。家里路由不在这两段：
            // 只发有线 IP 时 iOS 不去连 en0，日志里只有 9 字节 ACK。
            if Self.dashboardLAN(lan) {
                try requestSession(configuration, address: lan, includeWiFi: false)
                scheduleRetries([
                    (2.0, .dashboard(lan, false)),
                    (4.5, .dashboard(lan, true)),
                    (8.0, .wiredOnly("127.0.0.1")),
                ])
                stage("已请求在 \(lan):\(configuration.port) 启动 CarPlay（仪表热点）")
            } else {
                try requestInfrastructure(configuration, address: lan)
                scheduleRetries([
                    (2.5, .home(lan)),
                    (5.5, .wiredOnly(lan)),
                    (8.5, .wiredOnly("127.0.0.1")),
                ])
                stage("已请求在 \(lan):\(configuration.port) 启动 CarPlay（家里 Wi-Fi，无线参数）")
            }
            requested = true
            stage(.sessionRequested)
        default:
            stage(String(format: "未处理的配件消息 0x%04X", message.id))
        }
    }

    private enum SessionAttempt {
        case dashboard(String, Bool)
        case home(String)
        case wiredOnly(String)
    }

    /// 192.168.0.* / 192.168.49.* 是极核仪表热点网段。
    private static func dashboardLAN(_ ip: String) -> Bool {
        let parts = ip.split(separator: ".")
        guard parts.count == 4, parts[0] == "192", parts[1] == "168" else { return false }
        return parts[2] == "0" || parts[2] == "49"
    }

    private func scheduleRetries(_ items: [(TimeInterval, SessionAttempt)]) {
        for item in items {
            let attempt = item.1
            schedule(after: item.0) { [weak self] in
                guard let self, self.active, !self.controlConnected else { return }
                do {
                    let live = self.configuration ?? CPInfo.Configuration.default(deviceID: "")
                    switch attempt {
                    case .dashboard(let address, let includeWiFi):
                        try self.requestSession(live, address: address, includeWiFi: includeWiFi)
                    case .home(let address):
                        try self.requestInfrastructure(live, address: address)
                    case .wiredOnly(let address):
                        try self.requestSession(live, address: address, includeWiFi: false)
                    }
                } catch {
                    self.stage("跳过该次 StartSession：\(error.localizedDescription)")
                }
            }
        }
    }

    /// 家里 Wi-Fi：只带当前网的 SSID/密码和 AirPlay 公钥，不写有线 IP、不写信道。
    private func requestInfrastructure(_ configuration: CPInfo.Configuration, address: String) throws {
        let target = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            throw CPError.malformed("本机地址为空，暂不发 CarPlay 会话（等 Wi-Fi 地址恢复）")
        }
        guard let preset = CPWiFiDefaults.validated(), !preset.password.isEmpty else {
            let reason = CPWiFiDefaults.validationError() ?? "未保存当前网密码"
            stage("家里 Wi-Fi 无法按已入网方式发起（\(reason)），改为只发本机地址")
            try requestSession(configuration, address: target, includeWiFi: false)
            return
        }
        let wifi = CPIAP2.WiFiInfo(ssid: preset.ssid, password: preset.password, channel: 0)
        let key = CPAirPlayIdentity.publicKeyHex ?? ""
        stage("StartSession 无线 \(target):\(configuration.port) SSID=\(preset.ssid) 信道=不指定 公钥=\(key.isEmpty ? "无" : "已附")")
        try send(CPIAP2.carPlayStartSession(
            port: configuration.port,
            deviceID: configuration.deviceID,
            route: .infrastructure(address: target, wifi: wifi, publicKey: key)))
    }

    private func requestSession(_ configuration: CPInfo.Configuration,
                                address: String,
                                includeWiFi: Bool) throws {
        let target = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            throw CPError.malformed("本机地址为空，暂不发 CarPlay 会话（等 Wi-Fi 地址恢复）")
        }
        var wifiInfo: CPIAP2.WiFiInfo?
        if includeWiFi {
            guard let wifi = CPWiFiDefaults.validated() else {
                throw CPError.malformed(CPWiFiDefaults.validationError() ?? "Wi-Fi 预设无效")
            }
            if wifi.password.isEmpty {
                stage("未保存当前网密码，StartSession 不带入网（避免把家里 Wi-Fi 当成开放网络）")
            } else {
                wifiInfo = CPIAP2.WiFiInfo(ssid: wifi.ssid, password: wifi.password, channel: wifi.channel)
            }
        }
        stage("StartSession \(target):\(configuration.port)\(wifiInfo == nil ? "（不入网）" : "（带入网）")")
        try send(CPIAP2.carPlayStartSession(
            port: configuration.port,
            deviceID: configuration.deviceID,
            route: .wired(address: target, wifi: wifiInfo)))
    }
}

// MARK: - Wi-Fi 预设存取（同机 CarPlay 需要 SSID/密码/信道）

enum CPWiFiDefaults {
    struct Preset {
        var ssid: String
        var password: String
        var channel: UInt8
    }

    private static let defaults = UserDefaults.standard

    /// CarPlay 对 Wi-Fi 预设有硬性约束：SSID 1–32 字节、密码为空或 8–63 字节、信道 1–196。
    /// 不满足时 iOS 无法回连 7000 端口，表现为「已请求会话但永远等不到控制连接」。
    static func validated() -> Preset? {
        if let error = validationError() { return nil }
        let ssid = defaults.string(forKey: "cp.wifi.ssid") ?? ""
        let password = defaults.string(forKey: "cp.wifi.password") ?? ""
        let channel = UInt8(defaults.integer(forKey: "cp.wifi.channel"))
        return Preset(ssid: ssid, password: password, channel: channel)
    }

    /// 预设无效时的人类可读原因；nil 表示有效。
    static func validationError() -> String? {
        guard let ssid = defaults.string(forKey: "cp.wifi.ssid"), !ssid.isEmpty else {
            return "未配置 Wi-Fi 名称与密码，无法发起 CarPlay 会话（请在 CarPlay 页填写 Wi-Fi 预设）"
        }
        // 西里尔/希腊同形字符会让 iOS 认为预设网不存在，永远等不到 7000 回连（b340 日志实锤 Х U+0425）
        if let bad = lookalikeDescription(ssid) {
            return "Wi-Fi 名称含形近非英文字符（\(bad)），iOS 找不到这张网；请删掉后用英文输入法重填"
        }
        let password = defaults.string(forKey: "cp.wifi.password") ?? ""
        let channel = UInt8(defaults.integer(forKey: "cp.wifi.channel"))
        if ssid.utf8.count > 32 { return "Wi-Fi 名称超过 32 字节（当前 \(ssid.utf8.count)），iPhone 无法使用该预设" }
        if !password.isEmpty && !(8...63).contains(password.utf8.count) {
            return "Wi-Fi 密码需为 8–63 字节（开放网络留空），当前 \(password.utf8.count) 字节"
        }
        if channel != 0 && !(1...196).contains(Int(channel)) { return "Wi-Fi 信道无效（\(channel)）" }
        return nil
    }

    /// SSID 中的西里尔/希腊字符描述，无则 nil。
    static func lookalikeDescription(_ text: String) -> String? {
        var found: [String] = []
        for (index, scalar) in text.unicodeScalars.enumerated() {
            let value = scalar.value
            if (0x0400...0x04FF).contains(value) || (0x0370...0x03FF).contains(value) {
                found.append(String(format: "第%d个字符「%@」(U+%04X)", index + 1, String(scalar), value))
            }
        }
        return found.isEmpty ? nil : found.joined(separator: "、")
    }

    static func save(ssid: String, password: String, channel: UInt8) {
        defaults.set(ssid, forKey: "cp.wifi.ssid")
        defaults.set(password, forKey: "cp.wifi.password")
        defaults.set(Int(channel), forKey: "cp.wifi.channel")
    }

    static func clear() {
        defaults.removeObject(forKey: "cp.wifi.ssid")
        defaults.removeObject(forKey: "cp.wifi.password")
        defaults.removeObject(forKey: "cp.wifi.channel")
    }
}

/// 本机稳定配件 ID（MAC 形式，识别消息与 Bonjour 共用）。
enum CPDeviceID {
    static func persistent() -> String {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: "cp.deviceID") { return existing }
        var bytes = [UInt8](repeating: 0, count: 6)
        _ = SecRandomCopyBytes(kSecRandomDefault, 6, &bytes)
        bytes[0] = (bytes[0] & 0xFE) | 0x02 // 本地管理位
        let mac = bytes.map { String(format: "%02X", $0) }.joined(separator: ":")
        defaults.set(mac, forKey: "cp.deviceID")
        return mac
    }
}
