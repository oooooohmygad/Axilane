#if canImport(NinebotDashCore)
import SwiftUI
import CoreVideo
import NinebotDashCore

/// Private evaluation only. Uses original upstream renderer; never starts a transport.
/// Only the reviewed basic preview themes are exposed at this stage.
struct NativeDashboardPreview: View {
    @State private var model: NinebotDashboardModel = .zeehoSixTwoInch
    @State private var theme: DashboardTheme = .cyberSport
    @State private var frame: CGImage?
    @State private var renderError = false
    @State private var guides = false
    @State private var renderer = DashboardRenderer()
    @State private var simulator = DemoRideSimulator()
    @Environment(\.activeMainTab) private var tab
    private let themes: [DashboardTheme] = [.cyberSport, .daylightClean, .trackPro]
    private var compatible: [DashboardTheme] {
        themes.filter { $0.compatibility.supports(model: model) && !$0.capabilities.requiresNinebotBLE }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("原生主题 · 模拟预览（仅开发验证）")
                .font(.headline)
                .foregroundStyle(BentoTokens.text)
            Picker("仪表尺寸", selection: $model) {
                ForEach(NinebotDashboardModel.allCases) { value in
                    Text(value.displayName + " · " + value.resolutionText).tag(value)
                }
            }
            Picker("主题", selection: $theme) {
                ForEach(compatible) { value in Text(value.displayName).tag(value) }
            }
            if let frame {
                Image(decorative: frame, scale: 1)
                    .resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("模拟骑行仪表画面")
            } else {
                Text(renderError ? "原生渲染失败或主题不兼容" : "正在准备原生预览")
                    .font(.footnote)
            }
            Toggle("显示仪表避让区", isOn: $guides)
            Text("主题来源：NinebotDash · " + theme.author)
                .font(.caption).foregroundStyle(BentoTokens.secondary)
            Text("当前仅为模拟预览，不是实际车速、车辆控制或投屏。")
                .font(.caption).foregroundStyle(BentoTokens.secondary)
        }
        .padding(BentoTokens.cardInset)
        .background(BentoTokens.surface, in: RoundedRectangle(cornerRadius: BentoTokens.cardRadius))
        .onChange(of: model) { _, _ in
            frame = nil
            if !compatible.contains(theme), let first = compatible.first { theme = first }
        }
        .task(id: PreviewKey(model: model, theme: theme, guides: guides, tab: tab)) {
            frame = nil
            renderError = false
            guard tab == .mirror, compatible.contains(theme) else {
                renderError = tab == .mirror
                return
            }
            while !Task.isCancelled {
                let snapshot = simulator.advance(dt: 0.2, dashboardConnected: false)
                let profile = model.screenProfile
                if let buffer = renderer.renderPixelBuffer(snapshot: snapshot, theme: theme,
                                                           screenProfile: profile, drawKeepoutGuides: guides),
                   CVPixelBufferGetWidth(buffer) == model.width,
                   CVPixelBufferGetHeight(buffer) == model.height,
                   let image = renderer.makeCGImage(from: buffer) {
                    frame = image
                    renderError = false
                } else {
                    frame = nil
                    renderError = true
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
    }

    private struct PreviewKey: Equatable {
        let model: NinebotDashboardModel
        let theme: DashboardTheme
        let guides: Bool
        let tab: MainTab
    }
}
#endif
