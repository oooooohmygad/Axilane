import Foundation

/// Axilane Apple Pro design source of truth. No platform or runtime dependencies.
/// Shared by phone, widget, native instrument phone chrome and portable tests.
enum AppleProPalette {
    static let canvasLight: UInt32 = 0xE9EEEB
    static let canvasDark: UInt32 = 0x171A21
    static let surfaceLight: UInt32 = 0xFBFDFB
    static let surfaceDark: UInt32 = 0x232831
    static let elevatedLight: UInt32 = 0xF0F5F1
    static let elevatedDark: UInt32 = 0x2B323C
    static let inkLight: UInt32 = 0x152721
    static let inkDark: UInt32 = 0xF1F5FA
    static let secondaryLight: UInt32 = 0x52665D
    static let secondaryDark: UInt32 = 0xB7C3D0
    static let lineLight: UInt32 = 0xCCDAD1
    static let lineDark: UInt32 = 0x39434F
    static let accentLight: UInt32 = 0x267B65
    static let accentDark: UInt32 = 0x75C9EF
    static let onAccentLight: UInt32 = 0xFFFFFF
    static let onAccentDark: UInt32 = 0x152721
    static let selectionLight: UInt32 = 0xD7ECE3
    static let selectionDark: UInt32 = 0x334B54
    static let selectionInkLight: UInt32 = 0x165A49
    static let selectionInkDark: UInt32 = 0xB9E8FF
    static let chargeLight: UInt32 = 0x187445
    static let chargeDark: UInt32 = 0x71D5A5
    static let warningLight: UInt32 = 0x98500D
    static let warningDark: UInt32 = 0xF5C078
    static let dangerLight: UInt32 = 0xB92D36
    static let dangerDark: UInt32 = 0xFF9299
    static let lavender: UInt32 = 0xDDD9EE
    static let amber: UInt32 = 0xF2DFC2
    static let sage: UInt32 = 0xD7ECE3
    static let pink: UInt32 = 0xECD9E1
    static let sky: UInt32 = 0xD5E6F0
    static let lavenderDark: UInt32 = 0xAFA8D3
    static let amberDark: UInt32 = 0xDDBB89
    static let sageDark: UInt32 = 0x87BCA8
    static let pinkDark: UInt32 = 0xC8A3B6
    static let skyDark: UInt32 = 0x9DC8E0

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
