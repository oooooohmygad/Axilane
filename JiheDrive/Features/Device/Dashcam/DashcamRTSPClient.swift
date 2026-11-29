import Foundation
import Network

/// 极核记录仪 RTSP 拉流客户端（Novatek 方案：rtsp://192.168.1.254，裸地址无路径）。
/// 走 RTP/AVP/TCP interleaved 通道，H.264 载荷去包化成 Annex-B 访问单元回调上层。
/// 回调全部在内部串行队列触发，上层自行桥主线程。
final class DashcamRTSPClient {

    var onParameterSets: ((_ sps: Data, _ pps: Data) -> Void)?
    var onAccessUnit: ((_ annexB: Data) -> Void)?
    var onLog: ((_ text: String) -> Void)?
    var onError: ((_ text: String) -> Void)?

    private let host: String
    private let queue = DispatchQueue(label: "dashcam.rtsp")
    private var connection: NWConnection?
    private var inbound = Data()
    private var cseq = 0
    private var session = ""
    /// 请求-响应状态机：OPTIONS → DESCRIBE → SETUP → PLAY → 收流
    private enum Stage { case idle, options, describe, setup, play, streaming }
    private var stage: Stage = .idle
    private(set) var isRunning = false
    /// 诊断：连接是否已 ready、最近一次收到字节的时间（看门狗用）
    private var isReady = false
    private var lastActivityAt = Date()
    // RTP 去包化
    private var nalBuffer: [Data] = []
    private var fuBuffer: Data?
    private var fuType: UInt8 = 0

    init(host: String) { self.host = host }

    func start() {
        queue.async { self.startLocked() }
    }

    func stop() {
        queue.async { self.stopLocked(reason: nil) }
    }

    // MARK: - 内部（均在 queue 上执行）

    private func log(_ text: String) {
        onLog?(text)
    }

    private func startLocked() {
        guard !isRunning else { return }
        isRunning = true
        isReady = false
        lastActivityAt = Date()
        inbound = Data()
        stage = .idle
        cseq = 0
        session = ""
        nalBuffer = []
        fuBuffer = nil
        let connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: 554,
            using: .tcp)
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            self.queue.async {
                switch state {
                case .ready:
                    self.isReady = true
                    self.lastActivityAt = Date()
                    self.log("RTSP 已连上 \(self.host):554")
                    self.sendRequestLocked("OPTIONS")
                    self.receiveLoop()
                case .waiting(let error):
                    // 无线网络弱或路由未就绪时会长时间停在 waiting，之前这里静默无日志
                    if self.isRunning {
                        self.log("RTSP 连接等待中（8s 未 ready 将判超时）：\(error)")
                    }
                case .failed(let error):
                    if self.isRunning {
                        self.onError?("RTSP 连接失败：\(error.localizedDescription)")
                    }
                    self.stopLocked(reason: nil)
                default:
                    break
                }
            }
        }
        connection.start(queue: queue)
        scheduleWatchdogsLocked()
    }

    /// 两个看门狗：连接 8s 未 ready；ready 后 12s 无任何字节 → 报错断开。
    private func scheduleWatchdogsLocked() {
        queue.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.isRunning, !self.isReady else { return }
            self.onError?("RTSP 连接超时：8s 未连上 \(self.host):554（设备没开直播流或 554 端口不通）")
            self.stopLocked(reason: nil)
        }
        queue.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.isRunning, self.isReady else { return }
            let idle = Date().timeIntervalSince(self.lastActivityAt)
            if idle > 12 {
                self.onError?("RTSP 无响应：连接建立后 \(Int(idle))s 未收到任何字节（RTSP 请求被设备忽略）")
                self.stopLocked(reason: nil)
            }
        }
    }

    private func stopLocked(reason: String?) {
        guard isRunning else { return }
        isRunning = false
        stage = .idle
        connection?.cancel()
        connection = nil
        if let reason { log("RTSP 停止：\(reason)") }
    }

    private func sendRequestLocked(_ method: String) {
        guard let connection, isRunning else { return }
        cseq += 1
        var text = "\(method) rtsp://\(host) RTSP/1.0\r\nCSeq: \(cseq)\r\n"
        switch method {
        case "OPTIONS":
            break
        case "DESCRIBE":
            text += "Accept: application/sdp\r\n"
        case "SETUP":
            text += "Transport: RTP/AVP/TCP;interleaved=0-1\r\n"
            if !session.isEmpty { text += "Session: \(session)\r\n" }
        case "PLAY":
            text += "Session: \(session)\r\n"
        default:
            break
        }
        text += "User-Agent: JiheDrive\r\n\r\n"
        // OPTIONS 阶段先置位：响应到达时 handleResponse 才能按状态机推进
        if method == "OPTIONS" { stage = .options }
        connection.send(content: text.data(using: .utf8),
                        completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            self.queue.async {
                if let error {
                    if self.isRunning {
                        self.onError?("RTSP \(method) 发送失败：\(error)")
                    }
                    self.stopLocked(reason: nil)
                } else {
                    self.log("→ \(method)")
                }
            }
        })
    }

    private func receiveLoop() {
        guard let connection, isRunning else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] content, _, isComplete, error in
            guard let self else { return }
            self.queue.async {
                guard self.isRunning else { return }
                if let error {
                    self.onError?("RTSP 读取失败：\(error)")
                    self.stopLocked(reason: nil)
                    return
                }
                if isComplete {
                    self.onError?("RTSP 连接被设备关闭")
                    self.stopLocked(reason: nil)
                    return
                }
                if let content {
                    self.lastActivityAt = Date()
                    self.inbound.append(content)
                    self.parseInboundLocked()
                }
                self.receiveLoop()
            }
        }
    }

    /// 解析入站缓冲：RTSP 响应文本（"RTSP/" 开头）与 $ 通道头 RTP 包混排
    private func parseInboundLocked() {
        while !inbound.isEmpty {
            let bytes = [UInt8](inbound.prefix(4))
            if bytes.count >= 4, bytes[0] == 0x52, bytes[1] == 0x54, bytes[2] == 0x53, bytes[3] == 0x50 {
                // "RTSP" 开头：完整响应文本（\r\n\r\n 结尾）
                guard let end = findResponseEnd() else { return }
                let response = inbound.prefix(end)
                inbound = inbound.dropFirst(end)
                handleResponse(String(data: response, encoding: .utf8) ?? "")
                continue
            }
            if bytes[0] == 0x24 {
                // $ 通道字节 + 1 字节通道 + 2 字节长度
                guard inbound.count >= 4 else { return }
                let length = (Int(bytes[2]) << 8) | Int(bytes[3])
                guard inbound.count >= 4 + length else { return }
                let packet = inbound.dropFirst(4).prefix(length)
                inbound = inbound.dropFirst(4 + length)
                handleRTP(Data(packet))
                continue
            }
            // 未知数据（理论不应出现）：丢一个字节防卡死
            inbound.removeFirst()
        }
    }

    /// 找一段完整 RTSP 响应文本（\r\n\r\n 结尾）
    private func findResponseEnd() -> Int? {
        let bytes = [UInt8](inbound.prefix(8192))
        for index in 0..<(bytes.count - 3) {
            if bytes[index] == 0x0D, bytes[index + 1] == 0x0A,
               bytes[index + 2] == 0x0D, bytes[index + 3] == 0x0A {
                return index + 4
            }
        }
        return nil
    }

    private func handleResponse(_ text: String) {
        let lines = text.components(separatedBy: "\r\n")
        let statusLine = lines.first ?? ""
        guard statusLine.contains("200") else {
            log("← \(statusLine)")
            if stage == .describe || stage == .setup || stage == .play {
                onError?("设备拒绝 RTSP \(stage)（\(statusLine)）")
                stopLocked(reason: nil)
            }
            return
        }
        switch stage {
        case .options:
            stage = .describe
            sendRequestLocked("DESCRIBE")
        case .describe:
            // SDP：sprop-parameter-sets 解出 SPS/PPS（base64）
            for line in lines where line.contains("sprop-parameter-sets:") {
                let payload = line.components(separatedBy: "sprop-parameter-sets:").last ?? ""
                let parts = payload.trimmingCharacters(in: .whitespaces)
                    .components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count >= 2,
                   let sps = Data(base64Encoded: parts[0]),
                   let pps = Data(base64Encoded: parts[1]) {
                    onParameterSets?(sps, pps)
                    log("SDP 参数集就绪 SPS=\(sps.count)B PPS=\(pps.count)B")
                }
            }
            stage = .setup
            sendRequestLocked("SETUP")
        case .setup:
            for line in lines where line.lowercased().hasPrefix("session:") {
                session = line.components(separatedBy: ":").last?
                    .trimmingCharacters(in: .whitespaces) ?? ""
                if let semi = session.firstIndex(of: ";") {
                    session = String(session[..<semi])
                }
            }
            stage = .play
            sendRequestLocked("PLAY")
        case .play:
            stage = .streaming
            log("收流开始")
        default:
            break
        }
    }

    // MARK: - RTP / H.264 去包化

    private func handleRTP(_ packet: Data) {
        guard packet.count > 12 else { return }
        let bytes = [UInt8](packet)
        let version = bytes[0] >> 6
        guard version == 2 else { return }
        let marker = (bytes[1] & 0x80) != 0
        let csrcCount = Int(bytes[0] & 0x0F)
        var offset = 12 + csrcCount * 4
        if (bytes[0] & 0x10) != 0 {
            guard packet.count >= offset + 4 else { return }
            let extLength = (Int(bytes[offset + 2]) << 8) | Int(bytes[offset + 3])
            offset += 4 + extLength * 4
        }
        guard offset < packet.count else { return }
        depacketize(Data(packet.dropFirst(offset)), marker: marker)
    }

    /// RFC 3984：STAP-A(24) / FU-A(28) / 单 NAL；RTP marker 位 = 帧结束
    private func depacketize(_ payload: Data, marker: Bool) {
        guard let first = payload.first else { return }
        let nalType = first & 0x1F
        switch nalType {
        case 24:
            // STAP-A：多个 [2 字节长度][NAL]
            var offset = 1
            let base = payload.startIndex
            while offset + 2 <= payload.count {
                let size = (Int(payload[base + offset]) << 8) | Int(payload[base + offset + 1])
                offset += 2
                guard offset + size <= payload.count else { break }
                nalBuffer.append(Data(payload.dropFirst(offset).prefix(size)))
                offset += size
            }
            if marker { flushAccessUnit() }
        case 28:
            // FU-A：分片 NAL
            guard payload.count > 2 else { return }
            let base = payload.startIndex
            let fuIndicator = payload[base]
            let fuHeader = payload[base + 1]
            let startBit = (fuHeader & 0x80) != 0
            let endBit = (fuHeader & 0x40) != 0
            let realType = fuHeader & 0x1F
            if startBit {
                fuType = realType
                // 重组 NAL 头：F/NRI 来自 FU indicator，类型来自 FU header
                fuBuffer = Data([(fuIndicator & 0xE0) | realType])
            }
            fuBuffer?.append(payload.dropFirst(2))
            if endBit, let nal = fuBuffer {
                nalBuffer.append(nal)
                fuBuffer = nil
            }
            if marker { flushAccessUnit() }
        case 1...23:
            nalBuffer.append(payload)
            if marker { flushAccessUnit() }
        default:
            break
        }
    }

    private func flushAccessUnit() {
        guard !nalBuffer.isEmpty else { return }
        var annexB = Data()
        for nal in nalBuffer {
            annexB.append(contentsOf: [0, 0, 0, 1])
            annexB.append(nal)
        }
        nalBuffer = []
        fuBuffer = nil
        onAccessUnit?(annexB)
    }
}
