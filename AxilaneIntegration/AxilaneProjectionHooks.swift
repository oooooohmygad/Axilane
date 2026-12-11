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

/// 仪表「仪表尺寸」菜单：包内自足实现。
///
/// 运行时库的 `NinebotDashboardModel` 是 enum，只有 5 个 case，无法扩展；
/// 但菜单需要展示自动适配、台铃与摩托车等目标。因此这里内置一份扩展表，
/// 每项记录「显示名称 + 规格说明 + 对应的真实面板型号 + 共享选择 id」。
///
/// 选择结果同时写入 UserDefaults 的共享键（与 CarPlay 侧同一份），
/// 并把渲染面板切到该目标对应的真实型号。
@MainActor
public enum AxilaneInstrumentMenu {
    /// 共享选择键（与宿主 CarPlay 侧一致）
    public static let sharedKey = "axilane.instrument.target"

    public struct Item: Identifiable, Hashable {
        public let id: String
        public let title: String
        public let subtitle: String
        /// 对应的真实面板型号 rawValue；空字符串表示「自动适配」
        public let baseModelRawValue: String

        public var isAuto: Bool { baseModelRawValue.isEmpty }
    }

    public struct Group: Identifiable {
        public let id: String
        public let title: String
        public let items: [Item]
    }

    /// 当前选择（读取共享键）
    public static var selectedID: String {
        UserDefaults.standard.string(forKey: sharedKey) ?? "auto"
    }

    public static func apply(_ item: Item, controller: DashboardController) {
        UserDefaults.standard.set(item.id, forKey: sharedKey)
        guard !item.isAuto,
              let model = NinebotDashboardModel(rawValue: item.baseModelRawValue)
        else { return }
        controller.dashboardModel = model
    }

    public static func isSelected(_ item: Item, controller: DashboardController) -> Bool {
        selectedID == item.id
    }

    // MARK: - 菜单内容

    public static var groups: [Group] {
        [
            Group(id: "auto", title: "自动", items: [
                Item(id: "auto", title: "自动适配", subtitle: "按仪表上报尺寸自动适配", baseModelRawValue: "")
            ]),
            Group(id: "ninebot", title: "九号", items: [
                Item(id: "5inch", title: "九号 5 寸", subtitle: "848×480 · 主力推荐", baseModelRawValue: "5inch"),
                Item(id: "4.3inch", title: "九号 4.3 寸", subtitle: "480×272 · 紧凑小屏（实验）", baseModelRawValue: "4.3inch"),
                Item(id: "7inch", title: "九号 7 寸", subtitle: "1024×600 · 宽幅大屏（实验）", baseModelRawValue: "7inch"),
            ]),
            Group(id: "zeeho", title: "极核", items: [
                Item(id: "zeeho6.2inch", title: "极核 6.2 寸", subtitle: "1024×480 · PXC", baseModelRawValue: "zeeho6.2inch"),
                Item(id: "zeehoae3", title: "极核 AE3 5 寸", subtitle: "1600×770 · PXC", baseModelRawValue: "zeehoae3"),
            ]),
            Group(id: "tailing", title: "台铃", items: [
                Item(id: "tailing43", title: "台铃 4.3 寸 TL-DASH-V2", subtitle: "480×272 · PXC", baseModelRawValue: "4.3inch"),
                Item(id: "tailing7", title: "台铃 7 寸", subtitle: "1024×600 · 反向 TCP", baseModelRawValue: "7inch"),
            ]),
            Group(id: "cfmoto", title: "春风", items: [
                Item(id: "cfmoto5", title: "春风 5 寸", subtitle: "800×386 · PXC", baseModelRawValue: "5inch"),
                Item(id: "cfmoto62", title: "春风 6.2 寸", subtitle: "1024×515 · PXC", baseModelRawValue: "zeeho6.2inch"),
                Item(id: "cfmoto800MTX", title: "春风 800MT-X", subtitle: "1024×515 · EasyConn", baseModelRawValue: "zeeho6.2inch"),
            ]),
            Group(id: "kove", title: "凯越", items: [
                Item(id: "kove800XHard", title: "凯越 800X 硬汉", subtitle: "1280×640 · EYLink", baseModelRawValue: "7inch"),
                Item(id: "kove625X", title: "凯越 625X", subtitle: "640×480 · Yunmo", baseModelRawValue: "5inch"),
                Item(id: "kove450RR", title: "凯越 450RR / 450R", subtitle: "640×352 · EYLink", baseModelRawValue: "5inch"),
                Item(id: "kove650", title: "凯越 650", subtitle: "640×480 · Erya", baseModelRawValue: "5inch"),
            ]),
            Group(id: "honda", title: "本田", items: [
                Item(id: "hondaNS150LA", title: "本田 NS150LA", subtitle: "896×768 · EasyConn", baseModelRawValue: "7inch"),
                Item(id: "hondaNS150GX", title: "本田 NS150GX", subtitle: "1600×700 · EasyConn", baseModelRawValue: "zeehoae3"),
            ]),
            Group(id: "zongshen", title: "赛科龙", items: [
                Item(id: "zongshenRT150E", title: "赛科龙 RT150E 竖屏", subtitle: "480×720 · PXC", baseModelRawValue: "5inch"),
            ]),
            Group(id: "zxmoto", title: "张雪", items: [
                Item(id: "zxmoto820R", title: "张雪 820R", subtitle: "800×400 · EYLink", baseModelRawValue: "5inch"),
            ]),
            Group(id: "qjiang", title: "钱江", items: [
                Item(id: "qjSaisai600RS", title: "钱江 赛 600RS", subtitle: "800×480 · EasyConn", baseModelRawValue: "5inch"),
            ]),
            Group(id: "haojue", title: "豪爵", items: [
                Item(id: "sundiroUFR150", title: "豪爵 UFR150 VVL", subtitle: "800×384 · PXC", baseModelRawValue: "5inch"),
            ]),
            Group(id: "voge", title: "无极", items: [
                Item(id: "voge250RR", title: "无极 250RR", subtitle: "800×480 · EasyConn", baseModelRawValue: "5inch"),
                Item(id: "vogeDS800X", title: "无极 DS800X", subtitle: "800×480 · EasyConn", baseModelRawValue: "5inch"),
            ]),
            Group(id: "benelli", title: "贝纳利", items: [
                Item(id: "benelli552X", title: "贝纳利 552X", subtitle: "800×480 · EasyConn", baseModelRawValue: "5inch"),
            ]),
            Group(id: "zontes", title: "升仕", items: [
                Item(id: "zontes150D", title: "升仕 150D", subtitle: "1280×720 · EasyConn", baseModelRawValue: "7inch"),
                Item(id: "moriniXCape1200", title: "莫里尼 X-Cape 1200", subtitle: "1024×464 · Yunmo", baseModelRawValue: "zeeho6.2inch"),
            ]),
            Group(id: "shouqu", title: "首驱", items: [
                Item(id: "shouqu43", title: "首驱 4.3 寸", subtitle: "960×416 · 首驱 TCP", baseModelRawValue: "4.3inch"),
                Item(id: "shouqu5", title: "首驱 5 寸", subtitle: "800×432 · 首驱 TCP", baseModelRawValue: "5inch"),
                Item(id: "shouqu62", title: "首驱 6.2 寸", subtitle: "1024×512 · 首驱 TCP", baseModelRawValue: "zeeho6.2inch"),
            ]),
        ]
    }
}
#endif
