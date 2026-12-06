#if canImport(NinebotDashCore)
import SwiftUI
import CoreGraphics
import NinebotDashCore

struct NativeThemeThumbnail: View {
    let theme: DashboardTheme
    let model: NinebotDashboardModel
    let scale: Double
    @State private var image: CGImage?
    @State private var renderedKey: String?
    private var key: String { "\(theme.rawValue)|\(model.rawValue)|\(scale)" }

    var body: some View {
        Group {
            if let image, renderedKey == key {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
            } else {
                Text(!NativeThemeSelection.canRender(theme, model: model) ? "预览待核查" : renderedKey == key ? "原生预览生成失败" : "原生预览加载中")
                    .font(.caption2).foregroundStyle(BentoTokens.secondary)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: key) {
            let requested = key
            image = nil
            renderedKey = nil
            let next = await NativeThumbnailCache.shared.image(theme: theme, model: model, scale: scale)
            guard !Task.isCancelled else { return }
            image = next
            renderedKey = requested
        }
    }
}
#endif
