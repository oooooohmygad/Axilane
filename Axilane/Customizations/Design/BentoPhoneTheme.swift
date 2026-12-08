import SwiftUI

/// Existing host type aliases resolve to Apple Pro; no business logic.
enum BentoPhoneTheme {
    static let groupedBackground = AppleProColors.canvas
    static let surface = AppleProColors.surface
    static let surfaceAlt = AppleProColors.elevated
    static let elevated = AppleProColors.elevated
    static let canvasTop = AppleProColors.canvas
    static let label = AppleProColors.label
    static let secondary = AppleProColors.secondary
    static let ink = AppleProColors.label
    static let page: CGFloat = 16
    static let cardRadius: CGFloat = BentoTokens.cardRadius
    static let buttonRadius: CGFloat = 13
    static let tap: CGFloat = 44
    static let cardShadow = Color.clear
    static let softShadow = Color.black.opacity(0.08)
    static let largeTitle = Font.largeTitle.weight(.bold)
    static let title2 = Font.title2.weight(.semibold)
    static let headline = Font.headline
    static let callout = Font.callout
    static let footnote = Font.footnote
    static let caption = Font.caption
    static let captionStrong = Font.caption.weight(.semibold)
}
