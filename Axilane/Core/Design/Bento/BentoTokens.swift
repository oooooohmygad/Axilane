import SwiftUI
import UIKit

/// Compatibility names for inherited phone views. Palette owned by Apple Pro.
/// Native dashboard artwork and renderer themes never consume these values.
enum BentoTokens {
    static let canvasLight = AppleProPalette.canvasLight
    static let ink = AppleProPalette.inkLight
    static let lavender = AppleProPalette.lavender
    static let amber = AppleProPalette.amber
    static let lime = AppleProPalette.sage
    static let pink = AppleProPalette.pink
    static let sage = AppleProPalette.sage
    static let sky = AppleProPalette.sky
    static let controlRadius: CGFloat = 13
    static let cardRadius: CGFloat = 20
    static let heroRadius: CGFloat = 24
    static let pageInset: CGFloat = 16
    static let cardInset: CGFloat = 16
    static let spacing: CGFloat = 16
    static let controlHeight: CGFloat = 48
    static let canvas = AppleProColors.canvas
    static let surface = AppleProColors.surface
    static let elevated = AppleProColors.elevated
    static let secondary = AppleProColors.secondary
    static let text = AppleProColors.label
    static let coloredInk = AppleProColors.chipInk
    static let accentFill = AppleProColors.adaptive(AppleProPalette.sage, AppleProPalette.sageDark)
    static let actionInk = AppleProColors.action
    static let actionSurface = AppleProColors.adaptive(AppleProPalette.sage, AppleProPalette.sageDark)

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        AppleProColors.adaptive(light, dark)
    }
}
