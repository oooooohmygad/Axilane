#if canImport(NinebotDashCore) && AXILANE_NATIVE_TRANSPORT && DEBUG
import SwiftUI
import NinebotDashCore

/// Explicit stationary evaluation only. No automatic reconnect initiated by the UI,
/// no background casting and no simulated data labelled as real riding telemetry.
@MainActor
final class NativeBenchProjectionController: ObservableObject {
    enum Phase: Equatable { case idle, running, stopping }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var status = "未开始台架投屏"
    @Published private(set) var stats: NinebotStreamStats?
    @Published private(set) var resolution: String?
    @Published private(set) var submittedFrames: UInt64 = 0
    @Published private(set) var log: [String] = []
    private let transport = NativeProjectionTransport()
    private var task: Task<Void, Never>?
    private var runID = UUID()

    func start(config: NativeProjectionConfiguration, theme: DashboardTheme,
               maxScale: Double, powerSaving: Bool, confirmed: Bool) {
        guard phase == .idle, confirmed else { return }
        guard transport.startBench(configuration: config, theme: theme,
                                    confirmedStationaryBench: confirmed, powerSaving: powerSaving) else {
            status = "无法启动：主题不兼容或另一投屏会话占用资源"
            append(status)
            return
        }
        phase = .running
        submittedFrames = 0
        stats = nil
        resolution = nil
        status = "正在等待仪表连接"
        append("台架投屏：\(config.model.displayName) · \(config.effectiveFPS) FPS 上限")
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
                if self.transport.acceptsFrames {
                    var snapshot = simulator.advance(dt: min(0.25, max(0, now - lastFrame)),
                                                     dashboardConnected: self.transport.stats?.isConnected == true)
                    snapshot.maxScaleKmh = maxScale
                    if self.transport.submitBench(snapshot) { self.submittedFrames += 1 }
                }
                lastFrame = now
                // No catch-up burst: if rendering exceeds the period, skip missed slots.
                let remaining = max(0.001, interval - (ProcessInfo.processInfo.systemUptime - now))
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            }
        }
    }

    func stop(reason: String = "用户停止投屏") {
        guard phase == .running else { return }
        phase = .stopping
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

    private func append(_ value: String) {
        log.append(value)
        if log.count > 40 { log.removeFirst(log.count - 40) }
    }
}
#endif
