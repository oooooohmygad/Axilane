#if canImport(NinebotDashCore) && POLARIS_NATIVE_TRANSPORT && DEBUG
import SwiftUI
import NinebotDashCore

/// Explicit stationary evaluation only. No automatic reconnect initiated by the UI,
/// no background casting and no simulated data labelled as real riding telemetry.
@MainActor
final class NativeBenchProjectionController: ObservableObject {
    enum Phase: Equatable { case idle, preparing, running, stopping }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var status = "未开始台架投屏"
    @Published private(set) var stats: NinebotStreamStats?
    @Published private(set) var resolution: String?
    @Published private(set) var submittedFrames: UInt64 = 0
    @Published private(set) var log: [String] = []
    @Published private(set) var dataMode: NativeProjectionDataMode = .simulated
    private let gps = DashboardGPSProvider()
    private var gpsToken: UUID?
    private let transport = NativeProjectionTransport()
    private var task: Task<Void, Never>?
    private var runID = UUID()

    func start(config: NativeProjectionConfiguration, theme: DashboardTheme,
               maxScale: Double, powerSaving: Bool, confirmed: Bool,
               mode: NativeProjectionDataMode = .simulated) {
        guard phase == .idle, confirmed else { return }
        dataMode = mode
        if mode == .liveGPS {
            phase = .preparing
            status = "等待真实 GPS 数据，尚未开启投屏"
            gpsToken = gps.start()
            let id = UUID()
            runID = id
            task = Task { [weak self] in
                let start = ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled {
                    guard let self, self.runID == id, self.phase == .preparing else { return }
                    let now = Date()
                    if let gps = self.gps.reading, let speed = gps.speed(at: now) {
                        guard speed <= 5 else { self.stop(reason: "检测到移动，结束静止测试"); return }
                        self.begin(config: config, theme: theme, maxScale: maxScale,
                                   powerSaving: powerSaving, mode: mode)
                        return
                    }
                    self.status = self.gps.status
                    if ProcessInfo.processInfo.systemUptime - start > 30 {
                        self.stop(reason: "GPS 等待超时")
                        return
                    }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
        } else {
            begin(config: config, theme: theme, maxScale: maxScale, powerSaving: powerSaving, mode: mode)
        }
    }

    /// 把当前电量、GPS 里程与车速送入续航学习服务。
    private func feedRangeLearning() {
        let wall = Date()
        let battery = DashboardTelemetryAdapter.battery(now: wall)
        let trip = DashboardTripStore.shared.statistics
        let speed = gps.reading?.speed(at: wall) ?? 0
        RangeLearningService.shared.ingest(
            socPercent: battery?.soc,
            distanceKm: trip.distanceKm,
            speedKmh: speed,
            now: wall.timeIntervalSince1970
        )
    }

    private func begin(config: NativeProjectionConfiguration, theme: DashboardTheme,
                       maxScale: Double, powerSaving: Bool, mode: NativeProjectionDataMode) {
        guard transport.startBench(configuration: config, theme: theme,
                                    confirmedStationaryBench: true, powerSaving: powerSaving, mode: mode) else {
            stopGPS()
            phase = .idle
            task = nil
            status = "无法启动：主题不兼容或另一投屏会话占用资源"
            append(status)
            return
        }
        phase = .running
        submittedFrames = 0
        stats = nil
        resolution = nil
        status = "正在等待仪表连接"
        append("台架投屏：\(config.model.displayName) · \(mode.rawValue) · \(config.effectiveFPS) FPS 上限")
        let id = UUID()
        runID = id
        task = Task { [weak self] in
            let simulator = DemoRideSimulator()
            let start = ProcessInfo.processInfo.systemUptime
            var lastFrame = start
            var lastStatus = start - 1
            var lastStatusText = ""
            let interval = 1.0 / Double(config.effectiveFPS)
            while !Task.isCancelled {
                guard let self, self.runID == id, self.phase == .running else { return }
                let now = ProcessInfo.processInfo.systemUptime
                // 续航自学习：每帧把电量/里程/车速喂给学习服务。
                // 服务内部只在「车辆运行」时累计，且每掉 1% 电量结算一个样本。
                self.feedRangeLearning()
                if now - lastStatus >= 0.5 {
                    let current = self.transport.stats
                    self.stats = current
                    self.resolution = self.transport.negotiatedSizeText
                    self.status = current?.statusText ?? "等待连接状态"
                    if self.status != lastStatusText {
                        self.append(self.status)
                        lastStatusText = self.status
                    }
                    lastStatus = now
                    // Do not treat an asynchronous initial idle status as failure.
                    if now - start > 3, current?.isRunning == false {
                        self.stop(reason: "原生传输已停止")
                        return
                    }
                    if now - start > 30, current?.isConnected != true {
                        self.stop(reason: "连接等待超时，已请求停止")
                        return
                    }
                }
                var live: TelemetrySnapshot?
                var deadline: Date?
                if mode == .liveGPS {
                    let wall = Date()
                    let battery = DashboardTelemetryAdapter.battery(now: wall)
                    guard let reading = self.gps.reading,
                          let rawSpeed = reading.speed(at: wall), rawSpeed <= 5,
                          let snapshot = NativeLiveSnapshot.make(gps: reading, battery: battery, now: wall, estimate: self.gps.estimate(now: wall), trip: DashboardTripStore.shared.statistics),
                          snapshot.speedKmh <= 5 else {
                        self.stop(reason: "GPS 无效或检测到移动，停止真实数据台架测试")
                        return
                    }
                    live = snapshot
                    deadline = reading.observedAt.addingTimeInterval(3)
                    if let battery, let gpsDeadline = deadline {
                        deadline = min(gpsDeadline, battery.observedAt.addingTimeInterval(8))
                    }
                }
                if self.transport.acceptsFrames {
                    var snapshot: TelemetrySnapshot
                    if mode == .liveGPS {
                        guard let live else { self.stop(reason: "缺少真实数据"); return }
                        snapshot = live
                        snapshot.dashboardConnected = self.transport.stats?.isConnected == true
                    } else {
                        snapshot = simulator.advance(dt: min(0.25, max(0, now - lastFrame)),
                                                     dashboardConnected: self.transport.stats?.isConnected == true)
                    }
                    snapshot.maxScaleKmh = maxScale
                    let submitted = await self.transport.submitBench(snapshot, deadline: deadline)
                    guard !Task.isCancelled, self.runID == id, self.phase == .running else { return }
                    if submitted { self.submittedFrames += 1 }
                }
                lastFrame = now
                // No catch-up burst: if rendering exceeds the period, skip missed slots.
                let remaining = max(0.001, interval - (ProcessInfo.processInfo.systemUptime - now))
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            }
        }
    }

    func stop(reason: String = "用户停止投屏") {
        guard phase == .running || phase == .preparing else { return }
        phase = .stopping
        stopGPS()
        runID = UUID()
        task?.cancel()
        task = nil
        status = "等待本地资源清理"
        append(reason)
        transport.stop()
        let id = runID
        task = Task { [self] in
            while transport.state != .idle {
                // Fail closed: do not force release on a timer.
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled, runID == id else { return }
            }
            stats = nil
            resolution = nil
            phase = .idle
            status = "已停止（本地清理完成）"
            append(status)
            task = nil
        }
    }

    private func stopGPS() {
        if let token = gpsToken { gps.stop(token) }
        gpsToken = nil
    }

    private func append(_ value: String) {
        log.append(value)
        if log.count > 40 { log.removeFirst(log.count - 40) }
    }
}
#endif
