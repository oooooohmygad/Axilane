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
            guard let self, let id = note.userInfo?["modelID"] as? String else { return }
            // 目录条目（含扩展车型）：切到它对应的真实面板；自动适配不改型号
            if let entry = InstrumentDisplayCatalog.entry(id: id) {
                guard !entry.isAuto,
                      let base = NinebotDashboardModel(rawValue: entry.baseModelRawValue)
                else { return }
                self.selectModel(base)
                return
            }
            if let target = NinebotDashboardModel(rawValue: id) {
                self.selectModel(target)
            }
        }
    }

    /// 当前选中的目录条目 id（仪表尺寸与 CarPlay 车型共用那一项）。
    var selectedDisplayID: String {
        let shared = UserDefaults.standard.string(forKey: "axilane.instrument.target") ?? ""
        if InstrumentDisplayCatalog.entry(id: shared) != nil { return shared }
        return model.rawValue
    }

    /// 从目录选择。「自动适配」不改仪表渲染型号，只把共享选择置为自动，
    /// 镜像侧会按仪表上报尺寸协商（这就是自适应能力）。
    func selectDisplayID(_ id: String) {
        guard let entry = InstrumentDisplayCatalog.entry(id: id) else { return }
        UserDefaults.standard.set(id, forKey: "axilane.instrument.target")
        guard !entry.isAuto else {
            NotificationCenter.default.post(name: .axilaneInstrumentTargetSynced,
                                            object: nil, userInfo: ["modelID": id])
            return
        }
        if let base = NinebotDashboardModel(rawValue: entry.baseModelRawValue) {
            selectModel(base)
        }
        NotificationCenter.default.post(name: .axilaneInstrumentTargetSynced,
                                        object: nil, userInfo: ["modelID": id])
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
