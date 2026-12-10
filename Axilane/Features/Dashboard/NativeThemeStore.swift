#if canImport(NinebotDashCore)
import SwiftUI
import NinebotDashCore

/// One instance at the instrument tab host, shared by dashboard and gallery.
@MainActor
final class NativeThemeStore: ObservableObject {
    @Published private(set) var model: NinebotDashboardModel
    @Published private(set) var activeTheme: DashboardTheme?
    @Published private(set) var favorites: Set<DashboardTheme>
    @Published var guides = false
    @Published private(set) var maxScaleKmh: Double = 80
    /// 速度表满刻度的可选档位。25 档用于低速场景（例如儿童车/限速路段细看）。
    static let scaleOptions: [Double] = [25.0, 60, 80, 100, 120]
    private static let scaleKey = "axilane.preview.maxScaleKmh"
    private let defaults: UserDefaults
    private static let modelKey = "axilane.preview.model"
    private static let themeKey = "axilane.preview.theme"
    private static let favoritesKey = "axilane.preview.favorites"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedScale = defaults.double(forKey: Self.scaleKey)
        maxScaleKmh = Self.scaleOptions.contains(savedScale) ? savedScale : 80
        let selectedModel = defaults.string(forKey: Self.modelKey)
            .flatMap(NinebotDashboardModel.init(rawValue:)) ?? .zeehoSixTwoInch
        model = selectedModel
        activeTheme = NativeThemeSelection.resolved(
            DashboardTheme.fromSaved(defaults.string(forKey: Self.themeKey)), model: selectedModel)
        favorites = ThemeFavorites.decode(defaults.string(forKey: Self.favoritesKey))
        observeSharedTarget()
    }

    /// 监听 CarPlay 侧的目标切换，把仪表尺寸同步成同一项。
    private func observeSharedTarget() {
        NotificationCenter.default.addObserver(
            forName: .axilaneInstrumentTargetSynced, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let modelID = note.userInfo?["modelID"] as? String,
                  let target = NinebotDashboardModel.groupedByBrand
                    .flatMap(\.models)
                    .first(where: { $0.rawValue == modelID })
            else { return }
            self.selectModel(target)
        }
    }

    func selectModel(_ next: NinebotDashboardModel) {
        guard next != model else { return }
        let ip = defaults.string(forKey: "axilane.preview.targetIP") ?? ""
        if NinebotDashboardModel.isKnownDefaultIP(ip) {
            defaults.set("", forKey: "axilane.preview.targetIP")
        }
        defaults.set(0, forKey: "axilane.preview.targetFps")
        model = next
        defaults.set(next.rawValue, forKey: Self.modelKey)
        // 仪表尺寸与 CarPlay「输出设置 → 车型」共用同一份选择：
        // 这里选定后镜像侧立即跟随，菜单也来自同一张表。
        InstrumentTargetStore.shared.syncFromInstrument(modelID: next.rawValue)
        activeTheme = NativeThemeSelection.resolved(activeTheme, model: next)
        defaults.set(activeTheme?.rawValue, forKey: Self.themeKey)
    }

    @discardableResult
    func apply(_ theme: DashboardTheme) -> Bool {
        guard NativeThemeSelection.canRender(theme, model: model) else { return false }
        activeTheme = theme
        defaults.set(theme.rawValue, forKey: Self.themeKey)
        return true
    }

    func setMaxScale(_ value: Double) {
        guard Self.scaleOptions.contains(value) else { return }
        maxScaleKmh = value
        defaults.set(value, forKey: Self.scaleKey)
    }

    func toggleFavorite(_ theme: DashboardTheme) {
        favorites = ThemeFavorites.toggling(theme, in: favorites)
        defaults.set(ThemeFavorites.encode(favorites), forKey: Self.favoritesKey)
    }
}
#endif
