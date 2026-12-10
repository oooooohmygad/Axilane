import Foundation

/// 摩托车仪表剩余协议族：Erya / Kove24 / 台铃 7 寸 / 首驱。
///
/// 行为严格按实测连接方式实现，帧格式照抄事实字段，不做自行改动：
/// - Erya：与 EYLink 同族帧头（AA BB CC func + uint32LE 长度），媒体用 func 7。
/// - Kove24：69 字节头（内嵌名称与 BE16 宽高），画面帧 EE FD + BE32 长度。
/// - 台铃 7 寸：仪表反向连手机，监听 15456/15457/17818。
/// - 首驱：控制帧 16 字节头（uint32LE 命令/长度/标识），握手复用 0x70000010。
enum MotorcycleWire {
    static func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        for i in 0..<(MemoryLayout<T>.size) {
            data.append(UInt8(truncatingIfNeeded: value >> (8 * i)))
        }
    }

    static func appendBE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        for i in stride(from: MemoryLayout<T>.size - 1, through: 0, by: -1) {
            data.append(UInt8(truncatingIfNeeded: value >> (8 * i)))
        }
    }

    static func readLE<T: FixedWidthInteger>(_ data: Data, _ offset: Int, _ type: T.Type) -> T {
        let b = [UInt8](data)
        var value: T = 0
        for i in 0..<MemoryLayout<T>.size {
            value |= T(truncatingIfNeeded: b[offset + i]) << (8 * i)
        }
        return value
    }

    static func readBE<T: FixedWidthInteger>(_ data: Data, _ offset: Int, _ type: T.Type) -> T {
        let b = [UInt8](data)
        var value: T = 0
        for i in 0..<MemoryLayout<T>.size {
            value = (value << 8) | T(truncatingIfNeeded: b[offset + i])
        }
        return value
    }
}

// MARK: - Erya

/// Erya 投屏（TCP）：帧头与 EYLink 同族，媒体帧功能码为 7。
actor EryaSession {
    struct Parameters { let width: Int; let height: Int; let encoding: Int }

    private var socket: Int32 = -1
    private(set) var parameters: Parameters?
    private var sequence: UInt32 = 0

    var outputSize: (width: Int, height: Int)? {
        parameters.map { ($0.width, $0.height) }
    }

    static let maximumPayload = 2 * 1024 * 1024

    static func packet(_ function: UInt8, payload: Data = Data()) -> Data {
        var data = Data([0xAA, 0xBB, 0xCC, function, 0, 0, 0, 0])
        MotorcycleWire.appendLE(UInt32(payload.count), to: &data)
        data.append(payload)
        return data
    }

    /// 开始投屏（func 4）：payload = 短边 uint16LE、长边 uint16LE
    static func start(width: Int = 640, height: Int = 480) -> Data {
        let short = min(width, height), long = max(width, height)
        var payload = Data()
        MotorcycleWire.appendLE(UInt16(truncatingIfNeeded: short), to: &payload)
        MotorcycleWire.appendLE(UInt16(truncatingIfNeeded: long), to: &payload)
        return packet(4, payload: payload)
    }

    /// H.264 帧（func 7）：payload = uint32LE 毫秒 + Annex-B
    static func h264(_ frame: Data, milliseconds: UInt32) -> Data {
        var body = Data()
        MotorcycleWire.appendLE(milliseconds, to: &body)
        body.append(frame)
        return packet(7, payload: body)
    }

    /// 控制帧：`EY` + BE32 JSON 长度 + 4 字节保留 + JSON
    static func control(_ object: [String: Any]) throws -> Data {
        let json = try JSONSerialization.data(withJSONObject: object)
        var data = Data([0x45, 0x59])
        MotorcycleWire.appendBE(UInt32(json.count), to: &data)
        data.append(contentsOf: [0, 0, 0, 0])
        data.append(json)
        return data
    }

    /// 解析 OK 包（4F 4B + 11 字节）：宽/高在 [4..5]/[6..7]（uint16LE，向上取偶），编码在 [9..10]。
    static func parameters(fromOKPayload b: Data) -> Parameters? {
        let bytes = [UInt8](b)
        guard bytes.count >= 11 else { return nil }
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        let w = (u16(4) + 1) & ~1
        let h = (u16(6) + 1) & ~1
        guard (16...2560).contains(w), (16...2560).contains(h), w * h <= 4_194_304 else { return nil }
        return Parameters(width: w, height: h, encoding: u16(9))
    }

    func connect(host: String, port: UInt16, timeout: TimeInterval = 3) throws -> Parameters? {
        let fd = try BSDSocket.connect(host: host, port: port, timeout: timeout)
        socket = fd
        // 读 OK 包：先 2 字节前缀，再 11 字节参数
        let prefix = [UInt8](try BSDSocket.read(fd: fd, count: 2, timeout: timeout))
        guard prefix == [0x4F, 0x4B] else { throw MotorcycleProtocolError.handshake("Erya 未收到 OK 包") }
        let body = try BSDSocket.read(fd: fd, count: 11, timeout: timeout)
        guard let p = Self.parameters(fromOKPayload: body) else {
            throw MotorcycleProtocolError.handshake("Erya 尺寸无效")
        }
        parameters = p
        try BSDSocket.write(fd: fd, data: Self.start(width: p.width, height: p.height))
        return p
    }

    func send(h264 frame: Data) throws {
        guard socket >= 0 else { throw MotorcycleProtocolError.closed }
        sequence &+= 16
        try BSDSocket.write(fd: socket, data: Self.h264(frame, milliseconds: sequence))
    }

    func close() {
        if socket >= 0 { Darwin.close(socket); socket = -1 }
    }
}

// MARK: - Kove24

/// Kove24 投屏（TCP）：69 字节头内嵌名称与 BE16 宽高；画面帧 EE FD + BE32 长度。
actor Kove24Session {
    private var socket: Int32 = -1
    private(set) var width: Int?
    private(set) var height: Int?
    private var sequence: UInt32 = 0

    /// 心跳帧（实测）
    static let heartbeat = Data([0x02, 0x01, 0x00, 0x00, 0x00, 0x00])

    var outputSize: (width: Int, height: Int)? {
        guard let width, let height else { return nil }
        return (width, height)
    }

    /// 69 字节头：byte0 保留，1.. 名称，65..66 BE16 宽，67..68 BE16 高
    static func header(name: String, width: Int, height: Int) -> Data {
        let nameBytes = Array(name.utf8)
        var header = Data(repeating: 0, count: 69)
        header.replaceSubrange(1..<(1 + min(nameBytes.count, 64)), with: nameBytes.prefix(64))
        header[65] = UInt8((width >> 8) & 0xFF)
        header[66] = UInt8(width & 0xFF)
        header[67] = UInt8((height >> 8) & 0xFF)
        header[68] = UInt8(height & 0xFF)
        return header
    }

    /// 画面帧：EE FD + BE32 长度 + payload
    static func frame(payload: Data) -> Data {
        var data = Data([0xEE, 0xFD])
        MotorcycleWire.appendBE(UInt32(payload.count), to: &data)
        data.append(payload)
        return data
    }

    func connect(host: String, port: UInt16, name: String,
                 width: Int, height: Int, timeout: TimeInterval = 3) throws {
        let fd = try BSDSocket.connect(host: host, port: port, timeout: timeout)
        socket = fd
        self.width = width
        self.height = height
        try BSDSocket.write(fd: fd, data: Self.heartbeat)
        try BSDSocket.write(fd: fd, data: Self.header(name: name, width: width, height: height))
    }

    func send(h264 frame: Data) throws {
        guard socket >= 0 else { throw MotorcycleProtocolError.closed }
        sequence &+= 1
        try BSDSocket.write(fd: socket, data: Self.frame(payload: frame))
    }

    func close() {
        if socket >= 0 { Darwin.close(socket); socket = -1 }
    }
}

// MARK: - 台铃 7 寸（仪表反向连接手机）

/// 台铃 7 寸：手机监听三个端口，仪表主动连入。
/// - 视频 15456、心跳 15457、控制 17818
/// 视频首包为 69 字节：`0` + "android" + 补零到 65 + BE16 宽 + BE16 高。
final class TailingSevenChannel {
    struct Ports {
        var video: UInt16 = 15456
        var heartbeat: UInt16 = 15457
        var control: UInt16 = 17818
    }

    /// 视频头（实测 69 字节）
    static func videoHeader(width: UInt16, height: UInt16) -> Data {
        var header = Data([0])
        header.append(Data("android".utf8))
        header.append(Data(repeating: 0, count: 65 - header.count))
        MotorcycleWire.appendBE(width, to: &header)
        MotorcycleWire.appendBE(height, to: &header)
        return header
    }

    /// 控制帧：type, command, BE32 长度, payload；EE FD 额外补 0xFF。
    static func controlFrame(_ type: UInt8, _ command: UInt8, payload: Data = Data()) -> Data {
        var result = Data([type, command])
        MotorcycleWire.appendBE(UInt32(payload.count), to: &result)
        result.append(payload)
        if type == 0xEE && command == 0xFD { result.append(0xFF) }
        return result
    }
}

// MARK: - 首驱（SQ 控制帧）

/// 首驱：命令走 16 字节控制头（uint32LE 命令 / 长度 / 标识）。
/// 握手复用 PXC 的 `0x70000010` 探测体。
enum ShouquWire {
    struct Frame {
        let command: UInt32
        let identifier: UInt32
        let payload: Data
    }

    /// 控制帧头：command(LE32) + length(LE32) + 保留(4) + identifier(LE32)
    static func control(_ command: UInt32, identifier: UInt32 = 0, payload: Data = Data()) -> Data {
        var data = Data()
        MotorcycleWire.appendLE(command, to: &data)
        MotorcycleWire.appendLE(UInt32(payload.count + 16), to: &data)
        data.append(contentsOf: [0, 0, 0, 0])
        MotorcycleWire.appendLE(identifier, to: &data)
        data.append(payload)
        return data
    }

    /// 解析控制帧：长度在 [4..7]（LE32），标识在 [12..15]，其余为载荷。
    static func parse(_ header: Data, payload: Data) -> Frame? {
        guard header.count == 16 else { return nil }
        let command = MotorcycleWire.readLE(header, 0, UInt32.self)
        let length = Int(MotorcycleWire.readLE(header, 4, UInt32.self))
        guard (16...8192).contains(length) else { return nil }
        let identifier = MotorcycleWire.readLE(header, 12, UInt32.self)
        return Frame(command: command, identifier: identifier, payload: payload)
    }

    /// 应答标签映射（实测表）：命令 → (tag, 是否回显标识)
    static func replyTag(for command: UInt32, endingSession: Bool = false) -> (tag: UInt32, echoIdentifier: Bool)? {
        switch command {
        case 0x1_0011: return (0x1_0516, false)
        case 0x1_0451: return (0x1_04CE, false)
        case 0x1_0001, 0x7000_0020, 0x1_0041, 0x2_0001: return (command ^ 0, false)
        case 0x1_03E1: return (0x1_03E0, true)
        case 0x2_04C0: return (0x2_04EF, true)
        case 0x2_0490: return (0x2_04B2, true)
        case 0x2_0020: return (0x2_007C, true)
        case 0x2_0210: return (0x2_023D, true)
        case 0x2_01E0: return (endingSession ? 0x2_01C6 : 0x2_01C5, true)
        default: return nil
        }
    }
}

// MARK: - 共用 BSD socket

enum BSDSocket {
    static func connect(host: String, port: UInt16, timeout: TimeInterval) throws -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw MotorcycleProtocolError.socket("socket() 失败") }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else {
            Darwin.close(fd)
            throw MotorcycleProtocolError.socket("地址无效：\(host)")
        }
        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(fd)
            throw MotorcycleProtocolError.socket("connect 失败 errno=\(errno)")
        }
        return fd
    }

    static func write(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard var base = raw.baseAddress else { return }
            var remaining = raw.count
            while remaining > 0 {
                let sent = Darwin.send(fd, base, remaining, 0)
                guard sent > 0 else { throw MotorcycleProtocolError.socket("send 失败 errno=\(errno)") }
                remaining -= sent
                base = base.advanced(by: sent)
            }
        }
    }

    static func read(fd: Int32, count: Int, timeout: TimeInterval) throws -> Data {
        guard count > 0 else { return Data() }
        var buffer = [UInt8](repeating: 0, count: count)
        var received = 0
        while received < count {
            let got = Darwin.recv(fd, &buffer[received], count - received, 0)
            guard got > 0 else { throw MotorcycleProtocolError.socket("recv 失败 errno=\(errno)") }
            received += got
        }
        return Data(buffer)
    }
}

enum MotorcycleProtocolError: LocalizedError {
    case socket(String)
    case handshake(String)
    case closed

    var errorDescription: String? {
        switch self {
        case .socket(let s): return "仪表网络：\(s)"
        case .handshake(let s): return "仪表握手：\(s)"
        case .closed: return "仪表会话已关闭"
        }
    }
}
