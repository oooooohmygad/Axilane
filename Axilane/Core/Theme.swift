import SwiftUI
import UIKit

/// Axilane 手机界面视觉桥接：保留业务状态语义色与原有排版。
enum Theme {
    // MARK: - Axilane Color Bento phone surfaces
    // Keep semantic warning/control colors and original vehicle/theme artwork unchanged.
    static let groupedBackground = BentoPhoneTheme.groupedBackground
    static let surface = BentoPhoneTheme.surface
    static let surfaceAlt = BentoPhoneTheme.surfaceAlt
    static let elevated = BentoPhoneTheme.elevated
    static let canvasTop = BentoPhoneTheme.canvasTop

    static let label = BentoPhoneTheme.label
    static let secondary = BentoPhoneTheme.secondary
    static let tertiary = Color(uiColor: .tertiaryLabel)
    static let ink = BentoPhoneTheme.ink

    // MARK: - 分隔

    static let separator = Color(uiColor: .separator)
    static let opaqueSeparator = Color(uiColor: .opaqueSeparator)

    // MARK: - 强调色（语义，系统会随深浅微调）

    static let brand = Color(uiColor: .systemBlue)
    static let green = Color(uiColor: .systemGreen)
    static let orange = Color(uiColor: .systemOrange)
    static let red = Color(uiColor: .systemRed)
    static let teal = Color(uiColor: .systemTeal)
    static let indigo = Color(uiColor: .systemIndigo)
    static let yellow = Color(uiColor: .systemYellow)

    /// 寻车强调色
    static let find = Color(uiColor: .systemOrange)
    /// 解锁主按钮（锁车态）
    static let unlock = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.62, blue: 0.22, alpha: 1)
            : UIColor(red: 1.0, green: 0.48, blue: 0.10, alpha: 1)
    })
    /// 关锁主按钮（已解锁态）
    static let lock = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.35, green: 0.62, blue: 1.0, alpha: 1)
            : UIColor(red: 0.10, green: 0.45, blue: 0.92, alpha: 1)
    })

    // MARK: - 布局（8pt 网格，4pt 细分）

    static let page = BentoPhoneTheme.page
    static let cardRadius = BentoPhoneTheme.cardRadius
    static let buttonRadius = BentoPhoneTheme.buttonRadius
    static let tap = BentoPhoneTheme.tap

    // MARK: - 阴影（深色略加强，浅色保持极淡）

    static let cardShadow = BentoPhoneTheme.cardShadow

    static let softShadow = BentoPhoneTheme.softShadow

    // MARK: - 字号（Dynamic Type 默认值）

    static let largeTitle = BentoPhoneTheme.largeTitle
    static let title2 = BentoPhoneTheme.title2
    static let headline = BentoPhoneTheme.headline
    static let callout = BentoPhoneTheme.callout
    static let footnote = BentoPhoneTheme.footnote
    static let caption = BentoPhoneTheme.caption
    static let captionStrong = BentoPhoneTheme.captionStrong
}

/// 状态栏高度：GeometryReader 在 ignoresSafeArea 后 insets.top 经常是 0
enum ScreenMetrics {
    static var statusBarHeight: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let height = scenes.first?.statusBarManager?.statusBarFrame.height, height > 20 {
            return height
        }
        return 47
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }

    /// 「RRGGBB」十六进制字符串转色（设备快照/云端色值用）
    init(hexString: String) {
        var value: UInt64 = 0
        Scanner(string: hexString).scanHexInt64(&value)
        self.init(hex: UInt32(truncatingIfNeeded: value))
    }

    func mixed(with other: Color, amount: CGFloat) -> Color {
        let a = UIColor(self)
        let b = UIColor(other)
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        a.getRed(&ar, green: &ag, blue: &ab, alpha: &aa)
        b.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return Color(
            .sRGB,
            red: Double(ar + (br - ar) * amount),
            green: Double(ag + (bg - ag) * amount),
            blue: Double(ab + (bb - ab) * amount),
            opacity: Double(aa + (ba - aa) * amount)
        )
    }
}
