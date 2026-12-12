import Foundation

/// EYLink / EryaNet 仪表投屏输出。
///
/// 协议事实来自公开适配资料（端口、帧头、功能码），实现为本项目自写。
/// 覆盖车机：张雪 820R（EYLink）、凯越 800X 硬汉 / 450RR 系（EYLink TCP 11111/11113）。
///
/// 链路：
/// - TCP **11111**：镜像通道。先收仪表 `OK` 包得到画面参数，再发 `MIRROR_START`，
///   之后逐帧发 H.264。
/// - TCP **11113**：控制通道，收发 `EY` JSON（可选，仅用于读日志）。
///
/// 帧格式（小端）：
/// ```text
/// 头 12 字节: AA BB CC <func> 00 00 00 00 <uint32LE payloadLen>
/// payload    : 随 func 变化；视频帧 = uint32LE 时间戳 + Annex-B H.264
/// ```
/// 功能码：0 视频、4 MIRROR_START、5 MIRROR_STOP、6 WIDTH_HEIGHT。
enum EYLinkProtocol {
    enum Function: UInt8 {
        case video = 0
        case mirrorStart = 4
        case mirrorStop = 5
        case widthHeight = 6
    }

    /// 仪表回报的画面参数（`OK` 包）
    struct Negotiated {
        let width: Int
        let height: Int
        let fps: Int
        let bitrate: Int
    }

    static let defaultPort: UInt16 = 11111
    static let controlPort: UInt16 = 11113

    static func packet(function: Function, payload: Data = Data()) -> Data {
        var data = Data([0xAA, 0xBB, 0xCC, function.rawValue, 0, 0, 0, 0])
        appendUInt32(UInt32(payload.count), to: &data)
        data.append(payload)
        return data
    }

    static func mirrorStart(width: Int, height: Int) -> Data {
        var payload = Data()
        appendUInt16(UInt16(clamping: min(width, height)), to: &payload)
        appendUInt16(UInt16(clamping: max(width, height)), to: &payload)
        return packet(function: .mirrorStart, payload: payload)
    }

    static func mirrorStop() -> Data {
        packet(function: .mirrorStop)
    }

    static func widthHeight(width: Int, height: Int) -> Data {
        var payload = Data()
        appendUInt16(UInt16(clamping: width), to: &payload)
        appendUInt16(UInt16(clamping: height), to: &payload)
        return packet(function: .widthHeight, payload: payload)
    }

    static func video(frame: Data, timestamp: UInt32) -> Data {
        var payload = Data()
        appendUInt32(timestamp, to: &payload)
        payload.append(frame)
        return packet(function: .video, payload: payload)
    }

    /// 解析仪表回包。返回已识别的响应；无法识别返回 nil（调用方跳过）。
    static func parseReply(_ data: Data) -> Reply? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        // OK 包：4F 4B + 画面参数
        if bytes[0] == 0x4F, bytes[1] == 0x4B {
            return .ok(payload: Data(bytes.dropFirst(2)))
        }
        // TP 包：54 50
        if bytes[0] == 0x54, bytes[1] == 0x50 {
            return .tp(payload: Data(bytes.dropFirst(2)))
        }
        // AA BB … CC 0F：带 8 字节长度的数据包
        if bytes.count >= 4, bytes[0] == 0xAA, bytes[1] == 0xBB {
            guard let tailIndex = bytes.firstIndex(of: 0xCC), tailIndex + 1 < bytes.count,
                  bytes[tailIndex + 1] == 0x0F, bytes.count >= tailIndex + 10 else { return nil }
            let lengthBytes = Array(bytes[(tailIndex + 2)..<(tailIndex + 10)])
            let length = Int(lengthBytes[0]) | Int(lengthBytes[1]) << 8
                | Int(lengthBytes[2]) << 16 | Int(lengthBytes[3]) << 24
            guard length >= 0, length <= 2048 else { return nil }
            let start = tailIndex + 10
            let body = start < bytes.count ? Array(bytes[start...]) : []
            return .mirrorInfo(head: Array(bytes[2..<tailIndex]), body: body)
        }
        return nil
    }

    enum Reply {
        case ok(payload: Data)
        case tp(payload: Data)
        case mirrorInfo(head: [UInt8], body: [UInt8])
    }

    /// `OK` 包里的画面参数：宽高为 uint16LE，帧率与码率按需读取。
    /// 实测 820R 回报 800×368 @30fps / 3000kbps。
    static func negotiated(fromOKPayload payload: Data) -> Negotiated? {
        let bytes = [UInt8](payload)
        guard bytes.count >= 4 else { return nil }
        let width = Int(bytes[0]) | Int(bytes[1]) << 8
        let height = Int(bytes[2]) | Int(bytes[3]) << 8
        guard width > 0, height > 0, width <= 4096, height <= 4096 else { return nil }
        var fps = 30
        var bitrate = 3_000_000
        if bytes.count >= 5, bytes[4] > 0 { fps = Int(bytes[4]) }
        if bytes.count >= 9 {
            bitrate = Int(bytes[5]) | Int(bytes[6]) << 8 | Int(bytes[7]) << 16 | Int(bytes[8]) << 24
            if bitrate <= 0 || bitrate > 30_000_000 { bitrate = 3_000_000 }
        }
        return Negotiated(width: width, height: height, fps: fps, bitrate: bitrate)
    }

    static func appendUInt16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    static func appendUInt32(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}

/// EYLink 会话：连接仪表、完成握手、按帧发送。
///
/// 说明：编码仍由现有镜像转码器产出 Annex-B H.264，
/// 本类只负责 EYLink 的分包与发送，不重复实现编码。
actor EYLinkSession {
    private var mirrorSocket: Int32 = -1
    private var controlSocket: Int32 = -1
    private var sequence: UInt32 = 0
    private var negotiated: EYLinkProtocol.Negotiated?

    /// 已协商出的输出尺寸（优先按仪表回报）
    var outputSize: (width: Int, height: Int)? {
        negotiated.map { ($0.width, $0.height) }
    }

    /// 连接仪表。返回协商结果；失败抛错。
    @discardableResult
    func connect(host: String, port: UInt16 = EYLinkProtocol.defaultPort,
                 timeout: TimeInterval = 3) throws -> EYLinkProtocol.Negotiated {
        let fd = try Self.openTCP(host: host, port: port, timeout: timeout)
        mirrorSocket = fd

        // 先读一包，期望 OK 包带画面参数
        let header = try Self.read(fd: fd, count: 10, timeout: timeout)
        let bytes = [UInt8](header)
        guard bytes.count >= 2 else { throw EYLinkError.handshake("回包过短") }
        var okPayload = Data(bytes.dropFirst(2))
        if bytes[0] != 0x4F || bytes[1] != 0x4B {
            // 非 OK 包：继续读一包判断
            let more = try Self.read(fd: fd, count: 10, timeout: timeout)
            let moreBytes = [UInt8](more)
            guard moreBytes.count >= 2, moreBytes[0] == 0x4F, moreBytes[1] == 0x4B else {
                throw EYLinkError.handshake("未收到 OK 包")
            }
            okPayload = Data(moreBytes.dropFirst(2))
        }
        guard let info = EYLinkProtocol.negotiated(fromOKPayload: okPayload) else {
            throw EYLinkError.handshake("OK 包画面参数无效")
        }
        negotiated = info

        // 发送 MIRROR_START
        try Self.write(fd: fd, data: EYLinkProtocol.mirrorStart(width: info.width, height: info.height))
        return info
    }

    /// 发送一帧 H.264（Annex-B）。
    func send(frame: Data) throws {
        guard mirrorSocket >= 0 else { throw EYLinkError.closed }
        sequence &+= 1
        let packet = EYLinkProtocol.video(frame: frame, timestamp: sequence)
        try Self.write(fd: mirrorSocket, data: packet)
    }

    /// 定期上报手机窗口尺寸（官方每 2 秒一次）。
    func reportWindow(width: Int, height: Int) throws {
        guard mirrorSocket >= 0 else { throw EYLinkError.closed }
        try Self.write(fd: mirrorSocket, data: EYLinkProtocol.widthHeight(width: width, height: height))
    }

    func close() {
        if mirrorSocket >= 0 {
            _ = try? Self.write(fd: mirrorSocket, data: EYLinkProtocol.mirrorStop())
            Darwin.close(mirrorSocket)
            mirrorSocket = -1
        }
        if controlSocket >= 0 {
            Darwin.close(controlSocket)
            controlSocket = -1
        }
    }

    // MARK: - BSD socket

    private static func openTCP(host: String, port: UInt16, timeout: TimeInterval) throws -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw EYLinkError.socket("socket() 失败") }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else {
            Darwin.close(fd)
            throw EYLinkError.socket("地址无效：\(host)")
        }
        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(fd)
            throw EYLinkError.socket("connect 失败 errno=\(errno)")
        }
        return fd
    }

    private static func write(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard var base = raw.baseAddress else { return }
            var remaining = raw.count
            while remaining > 0 {
                let sent = Darwin.send(fd, base, remaining, 0)
                guard sent > 0 else { throw EYLinkError.socket("send 失败 errno=\(errno)") }
                remaining -= sent
                base = base.advanced(by: sent)
            }
        }
    }

    private static func read(fd: Int32, count: Int, timeout: TimeInterval) throws -> Data {
        var buffer = [UInt8](repeating: 0, count: count)
        let got = Darwin.recv(fd, &buffer, count, 0)
        guard got > 0 else { throw EYLinkError.socket("recv 失败 errno=\(errno)") }
        return Data(buffer.prefix(got))
    }
}

enum EYLinkError: LocalizedError {
    case socket(String)
    case handshake(String)
    case closed

    var errorDescription: String? {
        switch self {
        case .socket(let s): return "EYLink 网络：\(s)"
        case .handshake(let s): return "EYLink 握手：\(s)"
        case .closed: return "EYLink 会话已关闭"
        }
    }
}
