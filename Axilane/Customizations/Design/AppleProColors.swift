import SwiftUI
import UIKit

enum AppleProColors {
    static let canvas = adaptive(AppleProPalette.canvasLight, AppleProPalette.canvasDark)
    static let surface = adaptive(AppleProPalette.surfaceLight, AppleProPalette.surfaceDark)
    static let elevated = adaptive(AppleProPalette.elevatedLight, AppleProPalette.elevatedDark)
    static let label = adaptive(AppleProPalette.inkLight, AppleProPalette.inkDark)
    static let secondary = adaptive(AppleProPalette.secondaryLight, AppleProPalette.secondaryDark)
    static let line = adaptive(AppleProPalette.lineLight, AppleProPalette.lineDark)
    static let action = adaptive(AppleProPalette.accentLight, AppleProPalette.accentDark)
    static let onAction = adaptive(AppleProPalette.onAccentLight, AppleProPalette.onAccentDark)
    static let selectionFill = adaptive(AppleProPalette.selectionLight, AppleProPalette.selectionDark)
    static let selectionInk = adaptive(AppleProPalette.selectionInkLight, AppleProPalette.selectionInkDark)
    static let charge = adaptive(AppleProPalette.chargeLight, AppleProPalette.chargeDark)
    static let warning = adaptive(AppleProPalette.warningLight, AppleProPalette.warningDark)
    static let danger = adaptive(AppleProPalette.dangerLight, AppleProPalette.dangerDark)
    static let chargeOnDark = rgb(AppleProPalette.chargeDark)
    static let graphite = rgb(AppleProPalette.canvasDark)
    static let chipInk = rgb(AppleProPalette.inkLight)

    static func rgb(_ value: UInt32) -> Color { Color(uiColor: ui(value)) }

    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            ui(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func ui(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 255) / 255,
                green: CGFloat((value >> 8) & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    /// Existing semantic button fills retain their hue; choose readable text on each fill.
    static func readableInk(on color: Color, scheme: ColorScheme) -> Color {
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        let resolved = UIColor(color).resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard resolved.getRed(&r, green: &g, blue: &b, alpha: &a) else { return .white }
        func byte(_ x: CGFloat) -> UInt32 { UInt32((min(1, max(0, x)) * 255).rounded()) }
        let value = (byte(r) << 16) | (byte(g) << 8) | byte(b)
        return AppleProPalette.contrast(value, 0xFFFFFF) >= AppleProPalette.contrast(value, 0x000000)
            ? .white : .black
    }
}
