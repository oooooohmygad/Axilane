#if canImport(NinebotDashCore)
import SwiftUI
import CoreVideo
import NinebotDashCore

/// Serial renderer ownership. Keep simulated frames off the UI actor.
private actor NativePreviewRenderer {
    private let renderer = DashboardRenderer()
    private let simulator = DemoRideSimulator()
    private let nitro = NativeNitroPreview()

    func render(theme: DashboardTheme, model: NinebotDashboardModel, guides: Bool,
                liveSnapshot: TelemetrySnapshot? = nil, maxScaleKmh: Double = 80) -> CGImage? {
        guard NativeThemeSelection.canRender(theme, model: model) else { return nil }
        var snapshot = liveSnapshot ?? simulator.advance(dt: 0.2, dashboardConnected: false)
        snapshot.maxScaleKmh = maxScaleKmh
        snapshot = nitro.apply(to: snapshot, config: NativeNitroPreferences.load(), dt: 0.2)
        guard let buffer = renderer.renderPixelBuffer(snapshot: snapshot, theme: theme,
            screenProfile: model.screenProfile, drawKeepoutGuides: guides),
            CVPixelBufferGetWidth(buffer) == model.width,
            CVPixelBufferGetHeight(buffer) == model.height else { return nil }
        return renderer.makeCGImage(from: buffer)
    }
}

/// Shared native preview. No transport, no live vehicle speed, no fake image fallback.
@MainActor
struct NativeDashboardPreview: View {
    enum Mode: String, CaseIterable { case demo = "模拟骑行", gps = "手机测速", still = "静态预览" }
    let model: NinebotDashboardModel
    let theme: DashboardTheme
    let guides: Bool
    var allowsLive = false
    var displayMode: Mode? = nil
    var compact = false
    var maxScaleKmh: Double = 80
    @State private var mode: Mode = .demo
    @StateObject private var gps = DashboardGPSProvider()
    @State private var batteryLabel = "暂无有效设备数据"
    @State private var frame: CGImage?
    @State private var renderedKey: PreviewKey?
    @State private var renderError = false
    @State private var worker = NativePreviewRenderer()
    @Environment(\.activeMainTab) private var tab
    @Environment(\.scenePhase) private var scenePhase

    private var key: PreviewKey { PreviewKey(model: model, theme: theme, guides: guides,
                                              tab: tab, foreground: scenePhase == .active, mode: displayMode ?? mode, maxScaleKmh: maxScaleKmh) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if allowsLive {
                Picker("数据模式", selection: $mode) {
                    ForEach([Mode.demo, .gps], id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            if let frame, renderedKey == key {
                Image(decorative: frame, scale: 1)
                    .resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel(key.mode == .gps ? "手机 GPS 仪表画面" : "主题预览画面")
            } else {
                Text(renderError ? "原生渲染失败" : key.mode == .gps ? gps.status + " · 等待新鲜速度" : "正在准备原生预览")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, minHeight: 100)
            }
            if !compact {
            Text(key.mode == .demo ? "模拟骑行 · 非实时车速" : key.mode == .still ? "静态主题预览 · 非实时车速" : "手机 GPS / 可选 IMU · 非车机测速 · 功率未接入")
                .font(.caption).foregroundStyle(BentoTokens.secondary)
            if key.mode == .gps {
                Text(batteryLabel).font(.caption).foregroundStyle(BentoTokens.secondary)
            }
            Text(theme.displayName + " · " + theme.author + "（NinebotDash）")
                .font(.footnote).foregroundStyle(BentoTokens.text)
            }
        }
        .task(id: key) {
            let requested = key
            frame = nil
            renderedKey = nil
            renderError = false
            guard requested.tab == .mirror, requested.foreground else { return }
            let session = requested.mode == .gps ? gps.start(trackTrip: true) : nil
            defer { if let session { gps.stop(session) } }
            while !Task.isCancelled {
                var live: TelemetrySnapshot?
                if requested.mode == .still { live = TelemetrySnapshot(isSimulated: true) }
                if requested.mode == .gps {
                    let battery = DashboardTelemetryAdapter.battery()
                    batteryLabel = battery.map { "真实电池来源：\($0.source.rawValue)" } ?? "暂无有效设备数据"
                    live = NativeLiveSnapshot.make(gps: gps.reading, battery: battery, estimate: gps.estimate(), trip: DashboardTripStore.shared.statistics)
                    guard live != nil else {
                        frame = nil
                        renderedKey = nil
                        renderError = false
                        try? await Task.sleep(nanoseconds: 200_000_000)
                        continue
                    }
                }
                let image = await worker.render(theme: requested.theme, model: requested.model,
                                                guides: requested.guides, liveSnapshot: live, maxScaleKmh: requested.maxScaleKmh)
                guard !Task.isCancelled else { return }
                if requested.mode == .gps && gps.reading?.speed(at: Date()) == nil {
                    frame = nil; renderedKey = nil; continue
                }
                frame = image
                renderedKey = requested
                renderError = image == nil
                if requested.mode == .still { return }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
    }

    private struct PreviewKey: Equatable {
        let model: NinebotDashboardModel
        let theme: DashboardTheme
        let guides: Bool
        let tab: MainTab
        let foreground: Bool
        let mode: Mode
        let maxScaleKmh: Double
    }
}
#endif
