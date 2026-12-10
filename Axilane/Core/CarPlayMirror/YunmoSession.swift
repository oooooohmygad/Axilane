import Foundation

/// Yunmo 仪表投屏协议（TCP 8200）。
///
/// 行为严格对齐公开适配资料的实测连接方式：先发 `0xB0 [1,0,1]`，
/// 再发 `0xA0 [6]` 请求显示模式；随后从仪表读取尺寸与 ACK，
/// 逐帧发送 JPEG（命令 `0x1D`）。
///
/// 线格式（大端长度、小端字段混合，按实测）：
/// ```text
/// 帧 = FE FE FE FE <cmd> <lenHi> <lenLo> <lenHi+lenLo>  payload  <checksum>
/// checksum = sum(bytes from cmd 起) & 0xFF
/// JPEG 帧 = 40 字节头 + JPEG 数据 + 32 字节对齐补零
/// ```
actor YunmoSession {
    /// 解析出的仪表回包
    struct Reply {
        let command: UInt8
        let payload: Data
    }

    private var socket: Int32 = -1
    private var frameID: UInt32 = 0
    private(set) var panelWidth: Int?
    private(set) var panelHeight: Int?

    /// 每帧最大字节数（实测校验上限）
    private static let maximumPayload = 10_240
    /// JPEG 单帧上限
    private static let maximumJPEG = (65_535 - 1) * 32

    var outputSize: (width: Int, height: Int)? {
        guard let panelWidth, let panelHeight else { return nil }
        return (panelWidth, panelHeight)
    }

    // MARK: - 连接与握手

    /// 连接仪表并完成显示模式请求，返回协商到的面板尺寸。
    @discardableResult
    func connect(host: String, port: UInt16 = 8200,
                 timeout: TimeInterval = 3) throws -> (width: Int, height: Int)? {
        let fd = try Self.openTCP(host: host, port: port, timeout: timeout)
        socket = fd

        // 实测顺序：0xB0 初始化 → 0xA0 子命令 6 请求显示模式
        try Self.write(fd: fd, data: Self.simple(0xB0, Data([1, 0, 1])))
        try Self.write(fd: fd, data: Self.simple(0xA0, Data([6])))

        // 读回包直到拿到尺寸（最多若干包，避免无限等待）
        for _ in 0..<8 {
            let reply = try readReply(fd: fd, timeout: timeout)
            switch reply.command {
            case 0x32, 0x33:
                if let size = Self.dimensions(reply.payload) {
                    panelWidth = size.width
                    panelHeight = size.height
                    return size
                }
            case 0x34:
                throw YunmoError.rejected
            default:
                if let size = outputSize { return size }
            }
        }
        return outputSize
    }

    // MARK: - 发送画面

    /// 发送一帧 JPEG。帧 ID 由协议回显，用于 ACK 追踪。
    func send(jpeg: Data) throws {
        guard socket >= 0 else { throw YunmoError.closed }
        guard !jpeg.isEmpty, jpeg.count <= Self.maximumJPEG else {
            throw YunmoError.protocolFailure("JPEG 长度异常")
        }
        frameID &+= 1
        let packet = Self.jpegPacket(image: jpeg, id: frameID)
        try Self.write(fd: socket, data: packet)
    }

    /// 退出显示模式（实测收尾帧）
    func close() {
        guard socket >= 0 else { return }
        _ = try? Self.write(fd: socket, data: Self.simple(0xA0, Data([2])))
        _ = try? Self.write(fd: socket, data: Self.simple(0xA0, Data([5])))
        Darwin.close(socket)
        socket = -1
    }

    // MARK: - 编码

    /// 通用帧：FE FE FE FE cmd lenHi lenLo (lenHi+lenLo) payload checksum
    static func simple(_ command: UInt8, _ payload: Data) -> Data {
        precondition(payload.count <= maximumPayload)
        let hi = UInt8(truncatingIfNeeded: payload.count >> 8)
        let lo = UInt8(truncatingIfNeeded: payload.count & 255)
        var out = Data([254, 254, 254, 254, command, hi, lo, hi &+ lo])
        out.append(payload)
        out.append(out.dropFirst(4).reduce(UInt8(0), &+))
        return out
    }

    /// JPEG 帧：40 字节头 + JPEG + 32 字节对齐补零
    static func jpegPacket(image: Data, id: UInt32) -> Data {
        let padded = (image.count + 31) / 32 * 32
        let blocks = (padded + 32) / 32
        var header = [UInt8](repeating: 0, count: 40)
        header.replaceSubrange(0..<5, with: [254, 254, 254, 254, 0x1D])
        header[5] = UInt8(truncatingIfNeeded: blocks >> 8)
        header[6] = UInt8(truncatingIfNeeded: blocks & 255)
        header[7] = header[5] &+ header[6]
        func little(_ value: UInt32, _ offset: Int, _ count: Int) {
            for i in 0..<count { header[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * i)) }
        }
        little(UInt32(image.count), 8, 4)
        little(image.reduce(UInt32(0)) { ($0 + UInt32($1)) & 0xFFFF }, 12, 2)
        little(id, 16, 4)   // 媒体类型 0 = JPEG，仪表回显该帧 ID
        var out = Data(header)
        out.append(image)
        out.append(Data(repeating: 0, count: padded - image.count))
        return out
    }

    // MARK: - 解码

    /// 读一个完整回包：滑窗同步到 FE×4 + 非 FE，校验长度与校验和。
    private func readReply(fd: Int32, timeout: TimeInterval) throws -> Reply {
        var header = [UInt8](try Self.read(fd: fd, count: 8, timeout: timeout))
        var slips = 0
        while !(header.prefix(4).allSatisfy { $0 == 254 } && header[4] != 254) {
            guard slips < 4096 else { throw YunmoError.protocolFailure("Yunmo 同步失败") }
            header.removeFirst()
            header.append(try Self.read(fd: fd, count: 1, timeout: timeout)[0])
            slips += 1
        }
        let h = Array(header[4..<8])
        let length = Int(h[1]) << 8 | Int(h[2])
        guard length <= Self.maximumPayload, h[3] == h[1] &+ h[2] else {
            throw YunmoError.protocolFailure("Yunmo 长度校验失败")
        }
        let body = try Self.read(fd: fd, count: length, timeout: timeout)
        let checksum = try Self.read(fd: fd, count: 1, timeout: timeout)[0]
        let sum = (Data(h) + body).reduce(UInt8(0), &+)
        guard sum == checksum else { throw YunmoError.protocolFailure("Yunmo 校验失败") }
        return Reply(command: h[0], payload: body)
    }

    /// 尺寸：payload[4..5] 宽、[6..7] 高，均为大端；取偶数。
    static func dimensions(_ data: Data) -> (width: Int, height: Int)? {
        let b = [UInt8](data)
        guard b.count >= 8 else { return nil }
        let w = Int(b[4]) << 8 | Int(b[5])
        let h = Int(b[6]) << 8 | Int(b[7])
        guard (16...1920).contains(w), (16...1080).contains(h) else { return nil }
        return (w & ~1, h & ~1)
    }

    /// ACK 帧：payload[0] == 0 时，[1..4] 为小端帧 ID。
    static func ackID(_ data: Data) -> UInt32? {
        let b = [UInt8](data)
        guard b.count >= 5, b[0] == 0 else { return nil }
        return (0..<4).reduce(UInt32(0)) { $0 | UInt32(b[$1 + 1]) << ($1 * 8) }
    }

    // MARK: - BSD socket

    private static func openTCP(host: String, port: UInt16, timeout: TimeInterval) throws -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw YunmoError.socket("socket() 失败") }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else {
            Darwin.close(fd)
            throw YunmoError.socket("地址无效：\(host)")
        }
        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(fd)
            throw YunmoError.socket("connect 失败 errno=\(errno)")
        }
        return fd
    }

    private static func write(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard var base = raw.baseAddress else { return }
            var remaining = raw.count
            while remaining > 0 {
                let sent = Darwin.send(fd, base, remaining, 0)
                guard sent > 0 else { throw YunmoError.socket("send 失败 errno=\(errno)") }
                remaining -= sent
                base = base.advanced(by: sent)
            }
        }
    }

    private static func read(fd: Int32, count: Int, timeout: TimeInterval) throws -> Data {
        guard count > 0 else { return Data() }
        var buffer = [UInt8](repeating: 0, count: count)
        var received = 0
        while received < count {
            let got = Darwin.recv(fd, &buffer[received], count - received, 0)
            guard got > 0 else { throw YunmoError.socket("recv 失败 errno=\(errno)") }
            received += got
        }
        return Data(buffer)
    }
}

enum YunmoError: LocalizedError {
    case socket(String)
    case protocolFailure(String)
    case rejected
    case closed

    var errorDescription: String? {
        switch self {
        case .socket(let s): return "Yunmo 网络：\(s)"
        case .protocolFailure(let s): return "Yunmo 协议：\(s)"
        case .rejected: return "Yunmo 仪表拒绝显示请求"
        case .closed: return "Yunmo 会话已关闭"
        }
    }
}
