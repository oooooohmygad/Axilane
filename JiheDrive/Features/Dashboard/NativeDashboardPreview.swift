#if canImport(NinebotDashCore)
import SwiftUI
import CoreVideo
import NinebotDashCore

/// Serial renderer ownership. Keep simulated frames off the UI actor.
private actor NativePreviewRenderer {
    private let renderer = DashboardRenderer()
    private let simulator = DemoRideSimulator()

    func render(theme: DashboardTheme, model: NinebotDashboardModel, guides: Bool) -> CGImage? {
        guard NativeThemeSelection.canRender(theme, model: model) else { return nil }
        let snapshot = simulator.advance(dt: 0.2, dashboardConnected: false)
        guard let buffer = renderer.renderPixelBuffer(snapshot: snapshot, theme: theme,
            screenProfile: model.screenProfile, drawKeepoutGuides: guides),
            CVPixelBufferGetWidth(buffer) == model.width,
            CVPixelBufferGetHeight(buffer) == model.height else { return nil }
        return renderer.makeCGImage(from: buffer)
    }
}

/// Shared native preview. No transport, no live vehicle speed, no fake image fallback.
struct NativeDashboardPreview: View {
    let model: NinebotDashboardModel
    let theme: DashboardTheme
    let guides: Bool
    @State private var frame: CGImage?
    @State private var renderedKey: PreviewKey?
    @State private var renderError = false
    @State private var worker = NativePreviewRenderer()
    @Environment(\.activeMainTab) private var tab
    @Environment(\.scenePhase) private var scenePhase

    private var key: PreviewKey { PreviewKey(model: model, theme: theme, guides: guides,
                                              tab: tab, foreground: scenePhase == .active) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let frame, renderedKey == key {
                Image(decorative: frame, scale: 1)
                    .resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("模拟骑行仪表画面")
            } else {
                Text(renderError ? "原生渲染失败" : "正在准备原生预览")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, minHeight: 100)
            }
            Text("模拟骑行 · 仅开发预览 · 非实时车速")
                .font(.caption).foregroundStyle(BentoTokens.secondary)
            Text(theme.displayName + " · " + theme.author + "（NinebotDash）")
                .font(.footnote).foregroundStyle(BentoTokens.text)
        }
        .task(id: key) {
            let requested = key
            frame = nil
            renderedKey = nil
            renderError = false
            guard requested.tab == .mirror, requested.foreground else { return }
            while !Task.isCancelled {
                let image = await worker.render(theme: requested.theme, model: requested.model,
                                                guides: requested.guides)
                guard !Task.isCancelled else { return }
                frame = image
                renderedKey = requested
                renderError = image == nil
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
    }
}
#endif
