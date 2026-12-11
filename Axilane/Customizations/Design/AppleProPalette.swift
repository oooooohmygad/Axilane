import Foundation

/// POLARIS Aurora Blue Apple Pro design source of truth. No platform or runtime dependencies.
/// Shared by phone, widget, native instrument phone chrome and portable tests.
enum AppleProPalette {
    static let canvasLight: UInt32 = 0xEBF2F8
    static let canvasDark: UInt32 = 0x060D18
    static let surfaceLight: UInt32 = 0xF9FCFF
    static let surfaceDark: UInt32 = 0x0F1A2B
    static let elevatedLight: UInt32 = 0xE2EDF7
    static let elevatedDark: UInt32 = 0x17263D
    static let inkLight: UInt32 = 0x0C1D30
    static let inkDark: UInt32 = 0xF1F6FC
    static let secondaryLight: UInt32 = 0x455E78
    static let secondaryDark: UInt32 = 0x9EB6D2
    static let lineLight: UInt32 = 0xC6D8E8
    static let lineDark: UInt32 = 0x263852
    static let accentLight: UInt32 = 0x0B61B8
    static let accentDark: UInt32 = 0x5CC8FF
    static let onAccentLight: UInt32 = 0xFFFFFF
    static let onAccentDark: UInt32 = 0x061524
    static let selectionLight: UInt32 = 0xD6EBFF
    static let selectionDark: UInt32 = 0x153554
    static let selectionInkLight: UInt32 = 0x094C93
    static let selectionInkDark: UInt32 = 0xB8E6FF
    static let chargeLight: UInt32 = 0x107549
    static let chargeDark: UInt32 = 0x52DDA8
    static let warningLight: UInt32 = 0x98500D
    static let warningDark: UInt32 = 0xF5C078
    static let dangerLight: UInt32 = 0xB92D36
    static let dangerDark: UInt32 = 0xFF9299
    static let lavender: UInt32 = 0xDCE0F4
    static let amber: UInt32 = 0xF2E2C4
    static let sage: UInt32 = 0xD4ECE8
    static let pink: UInt32 = 0xECDCE6
    static let sky: UInt32 = 0xCFE8FA
    static let lavenderDark: UInt32 = 0xAEBAEA
    static let amberDark: UInt32 = 0xDDBB89
    static let sageDark: UInt32 = 0x86C2BA
    static let pinkDark: UInt32 = 0xC8A3BA
    static let skyDark: UInt32 = 0x8ECAF2

    static func luminance(_ value: UInt32) -> Double {
        func linear(_ channel: UInt32) -> Double {
            let v = Double(channel & 255) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(value >> 16) + 0.7152 * linear(value >> 8) + 0.0722 * linear(value)
    }

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}
