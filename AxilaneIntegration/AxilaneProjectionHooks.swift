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

#if canImport(NinebotDashCore)
import NinebotDashCore

/// 运行时设置页「仪表尺寸」菜单与宿主统一目录之间的桥接。
///
/// 运行时库的 `NinebotDashboardModel` 是 enum，只有 5 个 case，无法从外部扩展；
/// 而菜单需要展示自动适配、台铃与摩托车等扩展目标。这里把「选择」拆成两层：
/// - 选择结果写入 `InstrumentTargetStore`（与 CarPlay 共用同一份）
/// - 渲染与投屏仍使用该条目对应的真实面板型号 `baseModelRawValue`
@MainActor
public enum AxilaneInstrumentSelection {
    public static func apply(_ entry: InstrumentDisplayCatalog.Entry,
                             controller: DashboardController) {
        InstrumentTargetStore.shared.select(entry.id)
        guard !entry.isAuto,
              let model = NinebotDashboardModel(rawValue: entry.baseModelRawValue)
        else { return }
        controller.dashboardModel = model
    }

    public static func isSelected(_ entry: InstrumentDisplayCatalog.Entry,
                                  controller: DashboardController) -> Bool {
        InstrumentTargetStore.shared.targetID == entry.id
    }
}
#endif
