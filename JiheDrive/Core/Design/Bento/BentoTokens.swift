import SwiftUI
import UIKit

/// Axilane phone UI only. Never use these tokens in native dashboard theme rendering.
enum BentoTokens {
    static let canvasLight: UInt32 = 0xE8E8E6
    static let ink: UInt32 = 0x121214
    static let lavender: UInt32 = 0xA79CF4
    static let amber: UInt32 = 0xE5B354
    static let lime: UInt32 = 0xD8EE2E
    static let pink: UInt32 = 0xF2A6D8
    static let sage: UInt32 = 0x97AD7B
    static let sky: UInt32 = 0xA8CCF8
    static let controlRadius: CGFloat = 15
    static let cardRadius: CGFloat = 24
    static let heroRadius: CGFloat = 28
    static let pageInset: CGFloat = 14
    static let cardInset: CGFloat = 15
    static let spacing: CGFloat = 16
    static let controlHeight: CGFloat = 48
    static let canvas = adaptive(light: canvasLight, dark: 0x151517)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x242426)
    static let elevated = adaptive(light: 0xF5F5F3, dark: 0x303032)
    static let secondary = adaptive(light: 0x686866, dark: 0xB6B6B2)
    static let text = adaptive(light: ink, dark: 0xF5F5F3)
    static let coloredInk = Color(hex: ink)
    static let accentFill = Color(hex: lime)
    // For small text/icons on neutral surfaces, not on a saturated fill.
    static let actionInk = adaptive(light: 0x51438B, dark: lavender)
    static let actionSurface = Color(hex: lavender)

    private static func ui(_ rgb: UInt32) -> UIColor {
        UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            ui(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}
