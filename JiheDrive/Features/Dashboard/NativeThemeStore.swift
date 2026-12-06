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
    private let scaleKey = "axilane.preview.maxScaleKmh"
    private let defaults: UserDefaults
    private let modelKey = "axilane.preview.model"
    private let themeKey = "axilane.preview.theme"
    private let favoritesKey = "axilane.preview.favorites"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedScale = defaults.double(forKey: scaleKey)
        maxScaleKmh = [60.0, 80, 100, 120].contains(savedScale) ? savedScale : 80
        let selectedModel = defaults.string(forKey: modelKey)
            .flatMap(NinebotDashboardModel.init(rawValue:)) ?? .zeehoSixTwoInch
        model = selectedModel
        activeTheme = NativeThemeSelection.resolved(
            DashboardTheme.fromSaved(defaults.string(forKey: themeKey)), model: selectedModel)
        favorites = ThemeFavorites.decode(defaults.string(forKey: favoritesKey))
    }

    func selectModel(_ next: NinebotDashboardModel) {
        model = next
        defaults.set(next.rawValue, forKey: modelKey)
        activeTheme = NativeThemeSelection.resolved(activeTheme, model: next)
        defaults.set(activeTheme?.rawValue, forKey: themeKey)
    }

    @discardableResult
    func apply(_ theme: DashboardTheme) -> Bool {
        guard NativeThemeSelection.canRender(theme, model: model) else { return false }
        activeTheme = theme
        defaults.set(theme.rawValue, forKey: themeKey)
        return true
    }

    func setMaxScale(_ value: Double) {
        guard [60.0, 80, 100, 120].contains(value) else { return }
        maxScaleKmh = value
        defaults.set(value, forKey: scaleKey)
    }

    func toggleFavorite(_ theme: DashboardTheme) {
        favorites = ThemeFavorites.toggling(theme, in: favorites)
        defaults.set(ThemeFavorites.encode(favorites), forKey: favoritesKey)
    }
}
#endif
