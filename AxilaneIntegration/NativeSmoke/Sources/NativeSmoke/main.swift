import CoreVideo
import Foundation
import NinebotDashCore

let themes: [DashboardTheme] = [.cyberSport, .daylightClean, .trackPro]
let models = NinebotDashboardModel.allCases
let profiles = models.map { $0.screenProfile }
let expected: [String: String] = [
    "4.3inch": "480x272",
    "5inch": "848x480",
    "7inch": "1024x600",
    "zeeho6.2inch": "1024x480",
    "zeehoae3": "1600x770"
]
precondition(models.count == expected.count, "Review changed upstream model registry")
precondition(Set(models.map { $0.rawValue }) == Set(expected.keys))
for model in models {
    precondition(expected[model.rawValue] == "\(model.width)x\(model.height)")
}
let standard = ZeehoFrameSize(width: 1024, height: 480)
precondition(ZeehoFrameSize.negotiateSixTwoInch(reported: standard) == standard)
for model in models {
    precondition(Int(model.screenProfile.width) == model.width)
    precondition(Int(model.screenProfile.height) == model.height)
}
let simulator = DemoRideSimulator()
let snapshot = simulator.advance(dt: 0.1, dashboardConnected: false)
var count = 0
for profile in profiles {
    for theme in themes {
        precondition(profile.isCoveredBy(theme.compatibility))
        // Independent renderer per case; do not transfer cached state across themes.
        let renderer = DashboardRenderer()
        guard let frame = renderer.renderPixelBuffer(snapshot: snapshot, theme: theme, screenProfile: profile),
              CVPixelBufferGetWidth(frame) == Int(profile.width),
              CVPixelBufferGetHeight(frame) == Int(profile.height),
              renderer.makeCGImage(from: frame) != nil else {
            fatalError("Native renderer produced no valid frame: \(theme.rawValue) \(profile.width)x\(profile.height)")
        }
        count += 1
        print("PASS \(theme.rawValue) \(Int(profile.width))x\(Int(profile.height))")
    }
}
precondition(count == 15)
print("15 native rendering cases passed. No casting or IPA produced.")

let all = DashboardTheme.allCases
precondition(Set(all).count == all.count)
precondition(NativeThemeSelection.filtered(category: .all, style: nil, favorites: []).count == all.count)
let favoriteSet: Set<DashboardTheme> = [.cyberSport, .asuka]
let encoded = ThemeFavorites.encode(favoriteSet)
precondition(ThemeFavorites.decode(encoded) == favoriteSet)
precondition(Set(NativeThemeSelection.filtered(category: .favorites, style: nil, favorites: favoriteSet)) == favoriteSet)
precondition(NativeThemeSelection.filtered(category: .all, style: nil, favorites: favoriteSet).prefix(2).allSatisfy { favoriteSet.contains($0) })
precondition(NativeThemeSelection.filtered(category: .official, style: nil, favorites: []).allSatisfy { $0.tier == .official })
precondition(NativeThemeSelection.filtered(category: .community, style: nil, favorites: []).allSatisfy { $0.tier == .community })
for tag in ThemeStyleTag.allCases {
    let actual = NativeThemeSelection.filtered(category: .all, style: tag, favorites: [])
    precondition(Set(actual) == Set(all.filter { $0.styleTags.contains(tag) }))
}
for model in models {
    precondition(!NativeThemeSelection.canRender(.asuka, model: model))
    precondition(NativeThemeSelection.resolved(.asuka, model: model) != .asuka)
    for theme in themes {
        precondition(NativeThemeSelection.canRender(theme, model: model))
        precondition(NativeThemeSelection.resolved(theme, model: model) == theme)
    }
}
print("Registry, favorites, category/style filters and preview allowlist passed: \(all.count) registered themes.")
