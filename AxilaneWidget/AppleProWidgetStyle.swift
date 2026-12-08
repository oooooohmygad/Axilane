import SwiftUI

/// Widget-only presentation; snapshot provider and AppIntent execution stay unchanged.
enum AppleProWidgetStyle {
    static let chargeBadgeInk = AppleProColors.charge
    static let chargeBadgeFill = AppleProColors.charge.opacity(0.12)
    static let warningBadgeInk = AppleProColors.warning
    static let warningBadgeFill = AppleProColors.warning.opacity(0.12)
    static let islandInk = AppleProColors.rgb(AppleProPalette.inkDark)
    static let islandSecondary = AppleProColors.rgb(AppleProPalette.secondaryDark)
    static let islandLine = AppleProColors.rgb(AppleProPalette.lineDark)
    static let islandAccent = AppleProColors.rgb(AppleProPalette.accentDark)
    static let islandWarning = AppleProColors.rgb(AppleProPalette.warningDark)

    static func chargeTint(stale: Bool) -> Color {
        stale ? islandWarning : AppleProColors.chargeOnDark
    }
}
