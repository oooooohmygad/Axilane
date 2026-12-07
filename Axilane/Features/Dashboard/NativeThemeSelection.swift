#if canImport(NinebotDashCore)
import Foundation
import NinebotDashCore

/// Single catalog policy for the private preview. All metadata comes from the upstream registry.
/// Listing a theme does not grant permission to render or distribute its assets.
enum NativeThemeSelection {
    static let renderable: Set<DashboardTheme> = [.cyberSport, .daylightClean, .trackPro]

    enum Category: String, CaseIterable {
        case all = "全部", favorites = "收藏", official = "官方", community = "社区"
    }

    static func canRender(_ theme: DashboardTheme, model: NinebotDashboardModel) -> Bool {
        renderable.contains(theme) && theme.compatibility.supports(model: model)
            && !theme.capabilities.requiresNinebotBLE
    }

    static func resolved(_ saved: DashboardTheme?, model: NinebotDashboardModel) -> DashboardTheme? {
        if let saved, canRender(saved, model: model) { return saved }
        return DashboardTheme.allCases.first { canRender($0, model: model) }
    }

    static func filtered(category: Category, style: ThemeStyleTag?,
                         favorites: Set<DashboardTheme>) -> [DashboardTheme] {
        let base: [DashboardTheme]
        switch category {
        case .all: base = ThemeFavorites.pinnedFirst(favorites)
        case .favorites: base = ThemeFavorites.ordered(favorites)
        case .official: base = DashboardTheme.officialThemes
        case .community: base = DashboardTheme.communityThemes
        }
        return base.filter { theme in
            guard let style else { return true }
            return theme.styleTags.contains(style)
        }
    }
}
#endif
