#if canImport(NinebotDashCore)
import SwiftUI
import CoreGraphics
import CoreVideo
import NinebotDashCore

/// Bounded in-memory cache; only approved preview themes may produce an image.
/// Keys include the exact theme and upstream model, never just the display name.
actor NativeThumbnailCache {
    static let shared = NativeThumbnailCache()
    private struct Key: Hashable {
        let theme: DashboardTheme
        let model: NinebotDashboardModel
        let scale: Double
    }
    private var images: [Key: CGImage] = [:]
    private var order: [Key] = []
    private let capacity = 20

    func image(theme: DashboardTheme, model: NinebotDashboardModel, scale: Double) -> CGImage? {
        guard NativeThemeSelection.canRender(theme, model: model) else { return nil }
        let key = Key(theme: theme, model: model, scale: scale)
        if let hit = images[key] {
            order.removeAll { $0 == key }
            order.append(key)
            return hit
        }
        let renderer = DashboardRenderer()
        var snapshot = DemoRideSimulator().advance(dt: 0.1, dashboardConnected: false)
        snapshot.maxScaleKmh = scale
        guard let buffer = renderer.renderPixelBuffer(snapshot: snapshot, theme: theme,
                    screenProfile: model.screenProfile),
              CVPixelBufferGetWidth(buffer) == model.width,
              CVPixelBufferGetHeight(buffer) == model.height,
              let original = renderer.makeCGImage(from: buffer) else { return nil }
        let width = min(360, original.width)
        let height = max(1, Int((Double(width) * Double(original.height) / Double(original.width)).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(original, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else { return nil }
        images[key] = result
        order.append(key)
        while order.count > capacity { images.removeValue(forKey: order.removeFirst()) }
        return result
    }
}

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
                Text(NativeThemeSelection.canRender(theme, model: model) ? "原生预览加载中" : "预览待核查")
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
