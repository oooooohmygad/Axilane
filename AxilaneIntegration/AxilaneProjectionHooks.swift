// Axilane host boundary. No transport or vehicle protocol implementation.
#if os(iOS)
import Foundation

/// Called by the original MainActor controller, at its existing start/stop
/// boundaries. Each successful acquisition returns its own exact release action.
@MainActor
public struct AxilaneProjectionHooks {
    public let acquire: () -> (() -> Void)?
    public init(acquire: @escaping () -> (() -> Void)?) {
        self.acquire = acquire
    }
}
#endif

// 上游把方向控制放在被排除的应用入口 `NinebotDashApp.swift` 里。
// 宿主用自己的入口替代该文件后，运行时会引用到 `OrientationController`，
// 因此在这里提供等价实现，保持上游全屏仪表的方向行为不变。
#if os(iOS)
import UIKit

/// 与上游入口内同名类型保持一致的接口方向枚举（上游使用 UIInterfaceOrientationMask）。
@MainActor
public enum OrientationController {
    /// 上游入口的 AppDelegate 暴露的可变掩码；宿主入口在 supportedInterfaceOrientations 里读取它。
    public static var orientationMask: UIInterfaceOrientationMask = .allButUpsideDown

    public static func lockLandscape() {
        orientationMask = .landscape
        apply(request: .landscapeRight, needsLandscape: true)
    }

    public static func unlockToDefault() {
        orientationMask = .allButUpsideDown
        apply(request: .portrait, needsLandscape: false)
    }

    private static func apply(
        request: UIInterfaceOrientationMask,
        needsLandscape: Bool
    ) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            // 已经处于目标朝向时不再请求，避免旋转动画抖动
            if windowScene.interfaceOrientation.isLandscape == needsLandscape { continue }
            let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: request)
            windowScene.requestGeometryUpdate(prefs) { _ in }
        }
    }
}
#endif
