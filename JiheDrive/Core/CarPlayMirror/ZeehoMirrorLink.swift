import Foundation
import UIKit
import Network

/// 极核仪表 PXC 投屏会话。
/// 并发模型对齐 xmz28/CarWithin 的 PxcConnection / TailingConnection：
/// 1) 回连接受与逐条连接服务跑在全局并发队列，绝不与会话等待共用一条串行队列；
/// 2) 所有跨线程共享状态由一把 NSCondition 保护，状态变更一律 broadcast；
/// 3) 等协商用 condition.wait(until:)（自动放锁），退出循环后再 checkLocked 复检，
///    失败/关闭绝不会被误报成「协商完成」；
/// 4) 逐帧拉取由喂帧任务在视频通道同步读 0x72（参考实现 readFrameRequest），
///    读到即回帧；视频通道不启动额外读者，首帧带 8 字节前缀。
final class ZeehoMirrorLink {

    // MARK: - 显示档案

    struct DisplayProfile: Equatable {
        let width: Int
        let height: Int
        let name: String

        static let zeeho62 = DisplayProfile(width: 1024, height: 480, name: "极核 6.2 寸")
        static let zeeho62New = DisplayProfile(width: 1024, height: 488, name: "极核 6.2 寸(新批次)")
        static let zeehoSEPlus = DisplayProfile(width: 1600, height: 770, name: "极核 SE+ 5/5.5 寸")

        var outputSize: (width: Int, height: Int) {
            if width == 1024 && height == 488 { return (1024, 480) }
            return (width, height)
        }
    }

    static let knownProfiles: [DisplayProfile] = [.zeeho62, .zeeho62New, .zeehoSEPlus]

    var preferredProfile: DisplayProfile?

    static func acceptable(width: Int, height: Int) -> Bool {
        if knownProfiles.contains(where: { $0.width == width && $0.height == height }) { return true }
        return (240...1920).contains(width) && (240...1080).contains(height)
    }

    static func even(_ value: Int) -> Int { value & ~1 }

    // MARK: - 端口与身份

    struct Ports {
        let control: UInt16
        let auxiliary: UInt16
        let video: UInt16
        let announcement: UInt16

        static let standard = Ports(control: 10922, auxiliary: 10921, video: 10920, announcement: 10930)
        static let legacyAuxiliary: UInt16 = 10711
        static let legacyVideo: UInt16 = 10710
    }

    struct PhoneProfile {
        let packageName: String
        let versionCode: Int
        let model: String
        let systemVersion: String
        let width: Int
        let height: Int

        static func current() -> PhoneProfile {
            let screen = UIScreen.main
            return PhoneProfile(
                packageName: Bundle.main.bundleIdentifier ?? "com.qianxu.jihedrive",
                versionCode: Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
                model: "iPhone",
                systemVersion: UIDevice.current.systemVersion,
                width: Int(screen.bounds.width * screen.scale),
                height: Int(screen.bounds.height * screen.scale))
        }
    }

    enum State: Equatable {
        case idle
        case listening
        case announcing
        case negotiating
        case ready
        case streaming
        case failed(String)
        case closed
    }

    let width = 1024
    let height = 480

    private(set) var outputSize: (width: Int, height: Int) = (1024, 480)
    private(set) var negotiatedName: String = DisplayProfile.zeeho62.name

    // MARK: - 共享状态（全部由 condition 保护）

    private let condition = NSCondition()
    /// 监听回调专用串行队列：NWConnection 的接收缓冲按队列串行访问；
    /// 会话主流程跑在全局并发队列，二者分离，等待协商不会饿死回连回调。
    private let listenerQueue = DispatchQueue(label: "jihedrive.zeeho.listener", qos: .userInitiated)
    private var closed = true
    private var closeComplete = true
    private var failure: Error?
    private var listeners: [ZeehoMirrorListener] = []
    private var controlChannel: ZeehoMirrorChannel?
    private var auxiliaryChannel: ZeehoMirrorChannel?
    private var videoChannel: ZeehoMirrorChannel?
    private var heartbeat: DispatchSourceTimer?
    private var identity: ZeehoMirrorIdentity.Identity?
    private var huid: String?
    private var signedHUID: Data?
    private var configured = false
    private var mediaStarted = false
    private var mirrorStartSent = false
    private var targetIP: String = ""
    private var localIP: String = ""

    var onState: ((State) -> Void)?
    var onLog: ((String) -> Void)?

    var isClosed: Bool {
        condition.lock()
        defer { condition.unlock() }
        return closed
    }

    var currentState: State = .idle {
        didSet {
            if currentState != oldValue {
                DispatchQueue.main.async { [weak self] in self?.onState?(self?.currentState ?? .idle) }
            }
        }
    }

    // MARK: - 生命周期

    /// 启动会话。参考实现里 start 只初始化状态并起监听，绝不做异步 stop ——
    /// 否则 stop 闭包执行时会把刚置好的 closed 又改回 true。
    func start(localIP: String, targetIP: String) {
        condition.lock()
        guard closed else { condition.unlock(); return }
        self.localIP = localIP
        self.targetIP = targetIP
        outputSize = (1024, 480)
        negotiatedName = Self.DisplayProfile.zeeho62.name
        closed = false
        closeComplete = false
        failure = nil
        mirrorStartSent = false
        condition.unlock()
        currentState = .listening
        report("正在监听仪表回连端口…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in self?.runSession() }
    }

    func stop() { close() }

    /// 幂等关闭：重复调用会等前一次 close 真正完成，避免调用方以为关完了其实还在收尾。
    private func close() {
        condition.lock()
        if closed {
            while !closeComplete { condition.wait() }
            condition.unlock()
            return
        }
        closed = true
        let listenersNow = listeners
        let control = controlChannel
        let auxiliary = auxiliaryChannel
        let video = videoChannel
        let shouldNotify = failure == nil && mirrorStartSent
        listeners.removeAll()
        controlChannel = nil
        auxiliaryChannel = nil
        videoChannel = nil
        huid = nil
        signedHUID = nil
        configured = false
        mediaStarted = false
        mirrorStartSent = false
        // 唤醒所有等协商的线程，避免它们空等到超时
        condition.broadcast()
        condition.unlock()

        heartbeat?.cancel()
        heartbeat = nil

        // 发送停止通知不能占住调用线程（stop 常从 UI 线程调用），异步发出去
        if shouldNotify, let control,
           let payload = try? ZeehoMirrorFrame.json(["control": 0]),
           let frame = try? ZeehoMirrorFrame.encodeControl(command: 0x20590, identifier: UInt32.max,
                                                           payload: payload) {
            Task.detached { [weak self] in
                _ = try? await control.write(frame)
                self?.log("已通知仪表停止投屏（0x20590 control=0）")
            }
        }
        for listener in listenersNow { listener.stop() }
        control?.close()
        auxiliary?.close()
        video?.close()

        condition.lock()
        closeComplete = true
        let finalFailure = failure
        condition.broadcast()
        condition.unlock()
        // 失败关闭要把原因交给上层显示，不能笼统报「已关闭」
        if let finalFailure {
            currentState = .failed(finalFailure.localizedDescription)
        } else {
            currentState = .closed
        }
    }

    deinit {
        // deinit 不调用 close()：不等待、不发通知，直接释放资源
        condition.lock()
        closed = true
        closeComplete = true
        let listenersNow = listeners
        let channels = [controlChannel, auxiliaryChannel, videoChannel].compactMap { $0 }
        listeners.removeAll()
        controlChannel = nil
        auxiliaryChannel = nil
        videoChannel = nil
        condition.broadcast()
        condition.unlock()
        heartbeat?.cancel()
        heartbeat = nil
        for listener in listenersNow { listener.stop() }
        for channel in channels { channel.close() }
    }

    private func fail(_ error: Error) {
        condition.lock()
        let shouldFail = !closed && failure == nil
        if shouldFail { failure = error }
        condition.unlock()
        if shouldFail {
            log("极核投屏失败：\(error.localizedDescription)")
            close()
        }
    }

    /// 等待循环退出后必须复检：closed / failure 都算失败，绝不当成协商成功。
    private func checkLocked() throws {
        if let failure { throw failure }
        if closed { throw CPError.closed("会话已关闭") }
    }

    private func report(_ message: String) { log(message) }

    private func log(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onLog?(message) }
    }

    // MARK: - 会话主流程（全局并发队列，不占回连回调的队列）

    private func runSession() {
        do {
            let identity = try ZeehoMirrorIdentity.load()
            condition.lock()
            self.identity = identity
            condition.unlock()

            // 先全部监听，再请求仪表反向连接
            for port in [Ports.standard.control, Ports.standard.auxiliary, Ports.standard.video,
                         Ports.legacyAuxiliary, Ports.legacyVideo] {
                // 回连回调走独立串行队列（不与主流程共用），主流程在全局队列等待不会饿死它
                let listener = ZeehoMirrorListener(queue: listenerQueue)
                try listener.start(port: port) { [weak self] channel in
                    self?.accept(channel, port: port)
                }
                condition.lock()
                guard !closed else {
                    condition.unlock()
                    listener.stop()
                    throw CPError.closed("会话已关闭")
                }
                self.listeners.append(listener)
                condition.unlock()
            }
            log("已监听 \(localIP):\(Ports.standard.control)/\(Ports.standard.auxiliary)/\(Ports.standard.video)/\(Ports.legacyAuxiliary)/\(Ports.legacyVideo)")

            currentState = .announcing

            var probePort = Ports.standard.announcement
            var discoveredPackage: String?
            log("正在通过 mDNS（_EasyConn._tcp）查询仪表白名单包名…")
            if let endpoint = EasyConnDiscovery.find(expected: nil, timeout: 4) {
                log("mDNS 发现仪表 \(endpoint.address):\(endpoint.port)，白名单包名 \(endpoint.package)")
                if endpoint.address != targetIP {
                    log("mDNS 地址与当前目标 \(targetIP) 不一致，改用发现地址")
                    targetIP = endpoint.address
                }
                probePort = endpoint.port
                discoveredPackage = endpoint.package
            } else {
                log("mDNS 未发现 EasyConn 服务（旧固件或仪表不在投屏页），沿用 \(targetIP):\(probePort)")
            }

            let ownPackage = Bundle.main.bundleIdentifier ?? "com.qianxu.jihedrive"
            let primaryPackage = discoveredPackage ?? "com.motexaqixing.app.beta"
            // 本机就是 iPhone，phoneType 一律发 iOS：实测 Android 组会被仪表 6ms 断开拒绝，
            // iOS+官方Beta 才是命中组合（mDNS 拿到白名单包名时优先用它）。
            let probeVariants: [(phoneType: String, packageName: String, tag: String)] = [
                ("iOS", primaryPackage, discoveredPackage == nil ? "iOS+官方Beta包名" : "iOS+mDNS白名单包名"),
                ("iOS", ownPackage, "iOS+自家包名"),
                ("iOS", "com.cfmoto", "iOS+官方包名"),
                ("iOS", primaryPackage, "iOS+官方Beta包名（重试）"),
            ]
            var accepted = false
            var acceptedVariant = ""
            var lastProbeError: Error?
            for attempt in 1...4 {
                let variant = probeVariants[attempt - 1]
                let probeBody = try ZeehoMirrorFrame.json([
                    "packageName": variant.packageName,
                    "phoneType": variant.phoneType,
                ])
                let request = try ZeehoMirrorFrame.encodeControl(command: 0x70000010, payload: probeBody)
                let announcement: ZeehoMirrorChannel
                do {
                    announcement = try awaitConnect(host: targetIP, port: probePort,
                                                    name: "仪表公告通道#\(attempt)")
                } catch {
                    lastProbeError = error
                    log("投屏探测第 \(attempt) 次连接失败：\(error.localizedDescription)")
                    if attempt == 1 {
                        if let found = awaitAsync({ await Self.discoverDashboard(localIP: self.localIP, log: self.log) }),
                           let address = found {
                            targetIP = address
                        }
                    }
                    if attempt < 4 { Thread.sleep(forTimeInterval: 1.2) }
                    continue
                }
                let sentAt = Date()
                do {
                    try awaitWrite(announcement, request)
                    log("已发送投屏探测（\(request.count) 字节 · \(variant.tag)），等待仪表同意…")
                    // 实测：仪表应答帧的读法容易误判（19ms 断开即被当成拒绝），
                    // 但仪表其实已经接受并回连。以「控制通道是否回连」为准，不依赖应答帧。
                    var replied = false
                    if let reply = try? ZeehoMirrorFrame.decodeControl({ count in
                        try awaitRead(announcement, count: count, timeout: 1)
                    }), reply.command == 0x70000011,
                       (try? ZeehoMirrorFrame.object(reply.payload)["status"] as? Bool) == true {
                        replied = true
                        log("仪表回执同意（\(Int(Date().timeIntervalSince(sentAt) * 1000))ms）")
                    }
                    announcement.close()
                    // 等回连（应答成功或失败都等）：回连才是仪表真正开始投屏的信号。
                    let waitUntil = Date().addingTimeInterval(3)
                    var connected = false
                    while Date() < waitUntil {
                        condition.lock()
                        connected = controlChannel != nil
                        condition.unlock()
                        if connected || isClosed { break }
                        Thread.sleep(forTimeInterval: 0.05)
                    }
                    if replied || connected {
                        accepted = true
                        acceptedVariant = variant.tag
                        log("探测通过（\(variant.tag)，\(replied ? "回执+回连" : "以回连为准")），等待媒体协商…")
                        break
                    }
                    log("投屏探测第 \(attempt) 次未获回连（\(variant.tag)），重试…")
                } catch {
                    lastProbeError = error
                    log("投屏探测第 \(attempt) 次失败（\(variant.tag)）：\(error.localizedDescription)")
                    announcement.close()
                }
                if !accepted && attempt < 4 { Thread.sleep(forTimeInterval: 1.2) }
            }
            guard accepted else {
                let detail = lastProbeError.map { $0.localizedDescription } ?? "无响应"
                throw CPError.timeout("仪表未响应投屏探测（\(detail)）。请确认仪表停在「手机互联/投屏」等待页；仍失败请退出投屏页重进或重启仪表后再试")
            }
            if !acceptedVariant.isEmpty {
                log("探测命中参数：\(acceptedVariant)（下次构建据此收敛默认值）")
            }
            currentState = .negotiating
            log("仪表已接受请求，等待其回连与协商…")

            // CarWithin 式等待：wait(until:) 会释放锁，让回连/身份/开流回调能进来写状态并 broadcast
            let deadline = Date().addingTimeInterval(20)
            condition.lock()
            while !closed && failure == nil && (signedHUID == nil || videoChannel == nil || !mediaStarted) {
                if !condition.wait(until: deadline) {
                    condition.unlock()
                    throw CPError.timeout("媒体会话未就绪（请退出官方投屏后重新打开仪表投屏）")
                }
            }
            do {
                try checkLocked()
            } catch {
                condition.unlock()
                throw error
            }
            condition.unlock()

            currentState = .ready
            log("媒体协商完成，等待仪表逐帧请求")
        } catch {
            fail(error)
        }
    }

    // MARK: - 仪表 IP 自动发现

    static let discoveredAddressKey = "zeehoLastDiscoveredAddress"

    static func discoverDashboard(localIP: String, log: @escaping (String) -> Void) async -> String? {
        guard let parts = ipv4Parts(localIP) else { return nil }
        let prefix = "\(parts.0).\(parts.1).\(parts.2)"
        var candidates: [String] = []
        if let previous = UserDefaults.standard.string(forKey: discoveredAddressKey) {
            candidates.append(previous)
        }
        candidates.append("\(prefix).1")
        candidates.append("\(prefix).2")
        for host in 1...254 {
            candidates.append("\(prefix).\(host)")
        }
        var seen = Set<String>()
        candidates = candidates.filter { seen.insert($0).inserted && $0 != localIP }

        log("直连失败，开始自动发现仪表（/24 探测 10930，共 \(candidates.count) 个地址）…")
        var batchStart = 0
        while batchStart < candidates.count {
            let batch = Array(candidates[batchStart..<min(batchStart + 16, candidates.count)])
            batchStart += 16
            let hit: String? = await withTaskGroup(of: String?.self) { group in
                for address in batch {
                    group.addTask { await probePort(address, port: Ports.standard.announcement) ? address : nil }
                }
                var found: String?
                for await result in group {
                    if let result {
                        found = result
                        group.cancelAll()
                    }
                }
                return found
            }
            if let hit {
                UserDefaults.standard.set(hit, forKey: discoveredAddressKey)
                log("已在 \(hit) 发现仪表")
                return hit
            }
        }
        return nil
    }

    private static func ipv4Parts(_ address: String) -> (UInt8, UInt8, UInt8)? {
        let parts = address.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return nil }
        return (parts[0], parts[1], parts[2])
    }

    static func probePort(_ host: String, port: UInt16, timeout: TimeInterval = 1.2) async -> Bool {
        await withCheckedContinuation { continuation in
            guard let portValue = NWEndpoint.Port(rawValue: port) else {
                continuation.resume(returning: false)
                return
            }
            let connection = NWConnection(host: NWEndpoint.Host(host), port: portValue, using: .tcp)
            let queue = DispatchQueue(label: "jihedrive.probe")
            var finished = false
            let finish: (Bool) -> Void = { ok in
                if !finished {
                    finished = true
                    connection.cancel()
                    continuation.resume(returning: ok)
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                default: break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
            connection.start(queue: queue)
        }
    }

    private func awaitAsync<T>(_ work: @escaping () async -> T) -> T? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: T?
        Task.detached {
            result = await work()
            semaphore.signal()
        }
        semaphore.wait()
        return result
    }

    private func awaitConnect(host: String, port: UInt16, name: String) throws -> ZeehoMirrorChannel {
        log("正在连接\(name) \(host):\(port)…")
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<ZeehoMirrorChannel, Error>?
        Task.detached {
            do {
                let channel = try await ZeehoMirrorChannel.connect(host: host, port: port, name: name)
                result = .success(channel)
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 6) == .timedOut {
            throw CPError.timeout("连接\(name)超时——请确认仪表已开启投屏/互联功能")
        }
        switch result! {
        case .success(let channel):
            log("\(name)已连接")
            return channel
        case .failure(let error): throw error
        }
    }

    private func awaitRead(_ channel: ZeehoMirrorChannel, count: Int,
                           timeout: TimeInterval = 5, waitForFirstByte: Bool = false) throws -> Data {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<Data, Error>?
        Task.detached {
            do {
                let data = try await channel.readExactly(count, timeout: timeout,
                                                         waitForFirstByte: waitForFirstByte)
                result = .success(data)
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        switch result! {
        case .success(let data): return data
        case .failure(let error): throw error
        }
    }

    private func awaitWrite(_ channel: ZeehoMirrorChannel, _ data: Data) throws {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<Void, Error>?
        Task.detached {
            do {
                try await channel.write(data)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        switch result! {
        case .success: break
        case .failure(let error): throw error
        }
    }

    // MARK: - 仪表回连处理

    private func accept(_ channel: ZeehoMirrorChannel, port: UInt16) {
        condition.lock()
        guard !closed else {
            condition.unlock()
            channel.close()
            return
        }
        switch port {
        case Ports.standard.control:
            if controlChannel == nil { controlChannel = channel }
            condition.broadcast()
            condition.unlock()
            handleControl(channel)
        case Ports.standard.auxiliary, Ports.legacyAuxiliary:
            if auxiliaryChannel == nil { auxiliaryChannel = channel }
            condition.broadcast()
            condition.unlock()
            handleAuxiliary(channel, port: port)
        default:
            // 对齐参考实现：视频口回连只保存 channel，绝不启动读取循环。
            // 0x72 由喂帧任务在同一条通道上同步读、随即回帧；这里若另起读者会抢帧，
            // 导致喂帧任务永远看不到 0x72、仪表 10 秒无画面后断链。
            if videoChannel == nil {
                videoChannel = channel
            } else {
                channel.close()
                condition.unlock()
                return
            }
            condition.broadcast()
            condition.unlock()
        }
        log("仪表已回连 TCP\(port)")
    }

    private func handleControl(_ channel: ZeehoMirrorChannel) {
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                while !self.isClosed {
                    let request = try ZeehoMirrorFrame.decodeControl { count in
                        try self.awaitRead(channel, count: count, waitForFirstByte: true)
                    }
                    try await self.dispatchControl(request, channel: channel)
                }
            } catch {
                self.fail(error)
            }
        }
    }

    private func dispatchControl(_ request: ZeehoMirrorFrame.Control, channel: ZeehoMirrorChannel) async throws {
        var payload = Data()
        switch request.command {
        case 0x10000, 0x10740, 0x10040, 0x70000000:
            break
        case 0x20000:
            try await replyControl(request, channel: channel, payload: Data())
            try await startMirrorSession(on: channel)
            return
        case 0x10690, 0x10780:
            break
        case 0x103e0:
            let object = try? ZeehoMirrorFrame.object(request.payload)
            let sn = (object?["sn"]).map { "\($0)" } ?? ""
            log("仪表请求序列号校验（sn=\(sn)），已回执")
            try await replyControl(request, channel: channel, payload: Data())
            return
        case 0x10010:
            let object = try ZeehoMirrorFrame.object(request.payload)
            guard let name = object["HUName"] as? String, !name.isEmpty, name.utf8.count <= 128,
                  let huid = object["HUID"] as? String, !huid.isEmpty else {
                throw CPError.malformed("仪表设备资料不完整")
            }
            condition.lock()
            guard let identity else { condition.unlock(); throw CPError.closed("本机身份未就绪") }
            condition.unlock()
            let signature = try ZeehoMirrorIdentity.signHUID(identity, huid)
            let whitelistPackage = "com.motexaqixing.app.beta"
            payload = try ZeehoMirrorFrame.json([
                "pxcVersion": "1.0.2",
                "phoneUUID": identity.phoneID,
                "phoneBrand": "Apple",
                "phoneModel": "iPhone",
                "phoneOsVersion": UIDevice.current.systemVersion,
                "phoneOs": "iOS",
                "package": whitelistPackage,
                "packageName": whitelistPackage,
                "versionCode": Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
                "token": 0,
                "pubkey": try ZeehoMirrorIdentity.publicKeyDER(identity).base64EncodedString(),
                "encryptedHUID": signature.base64EncodedString(),
                "bluetoothName": "",
                "supportH264IFrame": true,
                "supportFunction": 128,
                "mirrorRequestReconnect": true,
            ])
            try await replyControl(request, channel: channel, payload: payload)
            condition.lock()
            self.huid = huid
            self.signedHUID = signature
            condition.broadcast()
            condition.unlock()
            log("仪表报告 HUName=\(name)，已回应本机 RSA2048 身份")
            return
        case 0x10450:
            let time = Int64(Date().timeIntervalSince1970 * 1_000)
            payload = try ZeehoMirrorFrame.json([
                "time": time,
                "currentTime": time + Int64(TimeZone.current.secondsFromGMT()) * 1_000,
                "currentTimeZone": TimeZone.current.identifier,
            ])
        case 0x80000010:
            return
        case 0x20021, 0x20031, 0x204c1, 0x20491, 0x20051, 0x20591, 0x205a1, 0x70000001:
            return
        default:
            log("极核扩展通知 0x\(String(request.command, radix: 16))（\(request.payload.count) 字节），已回复接收确认")
            try await channel.write(try ZeehoMirrorFrame.encodeControl(
                command: request.command &+ 1, identifier: request.identifier, payload: Data()))
            return
        }
        try await replyControl(request, channel: channel, payload: payload)
    }

    private func replyControl(_ request: ZeehoMirrorFrame.Control, channel: ZeehoMirrorChannel,
                              payload: Data) async throws {
        let reply = try ZeehoMirrorFrame.encodeControl(command: request.command &+ 1,
                                                       identifier: request.identifier, payload: payload)
        try await channel.write(reply)
    }

    private func sendControl(_ channel: ZeehoMirrorChannel, command: UInt32, identifier: UInt32,
                             object: [String: Any]) async throws {
        let payload = try ZeehoMirrorFrame.json(object)
        try await channel.write(try ZeehoMirrorFrame.encodeControl(command: command,
                                                                   identifier: identifier, payload: payload))
    }

    private static func phoneDisplay(mode: Int) -> [String: Any] {
        let screen = UIScreen.main
        let width = Int(screen.bounds.width * screen.scale)
        let height = Int(screen.bounds.height * screen.scale)
        return ["displayRotation": 0,
                "width": mode == 2 ? min(width, height) : width,
                "height": mode == 2 ? max(width, height) : height,
                "enableAccessibility": false,
                "enableAOAHid": false,
                "mode": mode]
    }

    private func startMirrorSession(on channel: ZeehoMirrorChannel) async throws {
        condition.lock()
        guard !mirrorStartSent else { condition.unlock(); return }
        mirrorStartSent = true
        condition.unlock()
        try await sendControl(channel, command: 0x204c0, identifier: 1, object: ["state": 0, "msg": ""])
        try await sendControl(channel, command: 0x20020, identifier: 2, object: Self.phoneDisplay(mode: 2))
        try await sendControl(channel, command: 0x20030, identifier: 3, object: Self.phoneDisplay(mode: 1))
        try await channel.write(try ZeehoMirrorFrame.encodeControl(command: 0x20050, identifier: 4))
        try await sendControl(channel, command: 0x205a0, identifier: 5, object: ["isMaskVisible": false])
        try await sendControl(channel, command: 0x20590, identifier: 6, object: ["control": 1])
        log("已发送开始投屏通知（0x20590 control=1），每 2 秒心跳保活")
        startHeartbeat(channel)
    }

    private func startHeartbeat(_ channel: ZeehoMirrorChannel) {
        heartbeat?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "jihedrive.zeeho.heartbeat"))
        var identifier: UInt32 = 7
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self, !self.isClosed else { return }
            let current = identifier
            identifier &+= 1
            Task.detached { [weak self] in
                guard let self else { return }
                do {
                    try await channel.write(try ZeehoMirrorFrame.encodeControl(
                        command: 0x70000000, identifier: current))
                } catch {
                    self.log("会话心跳发送失败：\(error.localizedDescription)")
                }
            }
        }
        timer.resume()
        heartbeat = timer
    }

    // MARK: - 媒体通道

    private func handleAuxiliary(_ channel: ZeehoMirrorChannel, port: UInt16) {
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                while !self.isClosed {
                    let request = try ZeehoMirrorFrame.decodeAuxiliary { count in
                        try self.awaitRead(channel, count: count, waitForFirstByte: true)
                    }
                    try await self.dispatchAuxiliary(request, channel: channel, port: port)
                }
            } catch {
                self.fail(error)
            }
        }
    }

    private func dispatchAuxiliary(_ request: ZeehoMirrorFrame.Auxiliary, channel: ZeehoMirrorChannel,
                                   port: UInt16) async throws {
        var payload = Data()
        let response: UInt16
        switch request.command {
        case 0x10:
            guard request.payload.count >= 4 else { throw CPError.malformed("媒体配置载荷不足 4 字节") }
            let width = request.payload.uint16LE(0)
            let height = request.payload.uint16LE(2)
            guard ZeehoMirrorLink.acceptable(width: Int(width), height: Int(height)) else {
                throw CPError.rejected("仪表媒体尺寸 \(width)×\(height) 与极核配置不符")
            }
            let output: (width: Int, height: Int)
            let name: String
            let reportedKnown = ZeehoMirrorLink.knownProfiles.first { $0.width == Int(width) && $0.height == Int(height) }
            condition.lock()
            let preferred = preferredProfile
            condition.unlock()
            if let preferred,
               reportedKnown == nil || reportedKnown == preferred {
                output = preferred.outputSize
                name = preferred.name
                if reportedKnown == nil {
                    log("按所选车型 \(preferred.name) 输出 \(output.width)×\(output.height)（仪表上报 \(width)×\(height)）")
                }
            } else if width == 1024 && height == 488 {
                output = DisplayProfile.zeeho62New.outputSize
                name = DisplayProfile.zeeho62New.name
            } else if let known = reportedKnown {
                output = known.outputSize
                name = known.name
            } else {
                output = (Self.even(Int(width)), Self.even(Int(height)))
                name = "极核仪表 \(Self.even(Int(width)))×\(Self.even(Int(height)))"
            }
            let encoder: UInt32 = request.payload.count >= 12 ? request.payload.uint32LE(8) : 2
            ZeehoMirrorFrame.appendLE(&payload, encoder == 0 ? UInt32(2) : encoder)
            ZeehoMirrorFrame.appendLE(&payload, UInt16(output.width))
            ZeehoMirrorFrame.appendLE(&payload, UInt16(output.height))
            response = 0x11
            condition.lock()
            configured = true
            outputSize = output
            negotiatedName = name
            condition.broadcast()
            condition.unlock()
            log("媒体配置已接受：仪表面板 \(width)×\(height)，投屏输出 \(name) \(output.width)×\(output.height) H.264")
        case 0x70:
            condition.lock()
            guard configured else {
                condition.unlock()
                throw CPError.rejected("仪表在配置完成前请求媒体启动")
            }
            mediaStarted = true
            condition.broadcast()
            condition.unlock()
            try await channel.write(try ZeehoMirrorFrame.encodeAuxiliary(command: 0x71, token: request.token))
            log("仪表要求开流，已回 0x71（等待仪表逐帧拉取）")
            return
        case 0x72:
            // 参考实现里 0x72 只从视频通道来，由喂帧任务直接读，不会走到这里。
            // 若媒体通道意外收到，记录但不置位，避免与视频通道的读者竞争。
            log("媒体通道 TCP\(port) 收到 0x72（预期来自视频通道）")
            return
        case 0x40:
            response = 0x41
        case 0x30:
            ZeehoMirrorFrame.appendLE(&payload, UInt32(5002))
            ZeehoMirrorFrame.appendLE(&payload, UInt32(1))
            response = 0x31
        case 0x60:
            payload = try ZeehoMirrorFrame.json(["supportFunction": 0])
            response = 0x61
        case 0x20:
            return
        default:
            response = 0x7f02
            log("媒体控制通道暂不支持 0x\(String(request.command, radix: 16))")
        }
        try await channel.write(try ZeehoMirrorFrame.encodeAuxiliary(command: response, token: request.token,
                                                                     payload: payload))
    }

    // MARK: - 视频发送

    /// 对齐参考实现 readFrameRequest()：喂帧任务直接在视频通道同步读 0x72 空帧，
    /// 读到即回一帧，全程同一任务，不与任何其他读者竞争这条通道。
    /// 返回 nil 表示会话已关闭或通道超时，上层据此退出。
    func waitForFrameRequest(timeout: TimeInterval = 5) -> Bool {
        condition.lock()
        let channel = videoChannel
        let open = !closed && failure == nil
        condition.unlock()
        guard open, let channel else { return false }
        do {
            let request = try ZeehoMirrorFrame.decodeAuxiliary { count in
                try self.awaitRead(channel, count: count, timeout: timeout, waitForFirstByte: false)
            }
            guard request.command == 0x72, request.payload.isEmpty else {
                log("视频通道收到非预期命令 0x\(String(request.command, radix: 16))（\(request.payload.count) 字节）")
                return false
            }
            return true
        } catch {
            fail(error)
            return false
        }
    }

    func sendVideoFrame(_ accessUnit: Data, first: Bool) {
        condition.lock()
        guard let channel = videoChannel, !closed else { condition.unlock(); return }
        condition.unlock()
        do {
            let packet = try ZeehoMirrorFrame.encodeVideo(accessUnit, includePrefix: first)
            try awaitWrite(channel, packet)
            condition.lock()
            if currentState != .streaming { currentState = .streaming }
            condition.unlock()
        } catch {
            fail(error)
        }
    }
}
