import Foundation

@main
struct AppleProPaletteTests {
    static func main() {
        let pairs: [(UInt32, UInt32)] = [
            (AppleProPalette.inkLight, AppleProPalette.canvasLight),
            (AppleProPalette.inkDark, AppleProPalette.canvasDark),
            (AppleProPalette.inkLight, AppleProPalette.surfaceLight),
            (AppleProPalette.inkDark, AppleProPalette.surfaceDark),
            (AppleProPalette.secondaryLight, AppleProPalette.surfaceLight),
            (AppleProPalette.secondaryDark, AppleProPalette.surfaceDark),
            (AppleProPalette.accentLight, AppleProPalette.surfaceLight),
            (AppleProPalette.accentDark, AppleProPalette.surfaceDark),
            (AppleProPalette.onAccentLight, AppleProPalette.accentLight),
            (AppleProPalette.onAccentDark, AppleProPalette.accentDark),
            (AppleProPalette.selectionInkLight, AppleProPalette.selectionLight),
            (AppleProPalette.selectionInkDark, AppleProPalette.selectionDark),
            (AppleProPalette.chargeLight, AppleProPalette.surfaceLight),
            (AppleProPalette.chargeDark, AppleProPalette.surfaceDark),
            (AppleProPalette.warningLight, AppleProPalette.surfaceLight),
            (AppleProPalette.warningDark, AppleProPalette.surfaceDark),
            (AppleProPalette.dangerLight, AppleProPalette.surfaceLight),
            (AppleProPalette.dangerDark, AppleProPalette.surfaceDark)
        ]
        for (foreground, background) in pairs {
            let contrast = AppleProPalette.contrast(foreground, background)
            precondition(contrast >= 4.5, "Apple Pro text contrast: \(foreground) / \(background): \(contrast)")
        }
        for fill in [AppleProPalette.lavender, AppleProPalette.amber, AppleProPalette.sage,
                     AppleProPalette.pink, AppleProPalette.sky, AppleProPalette.lavenderDark,
                     AppleProPalette.amberDark, AppleProPalette.sageDark, AppleProPalette.pinkDark,
                     AppleProPalette.skyDark] {
            precondition(AppleProPalette.contrast(AppleProPalette.inkLight, fill) >= 4.5)
        }
        print("Apple Pro semantic palette contrast contracts passed")
    }
}
