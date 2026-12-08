import SwiftUI
import UIKit

/// Axilane phone appearance values, separated from host semantic state colors.
/// Keep the reviewed layout and typography exactly; native dashboard themes do not consume this API.
enum BentoPhoneTheme {
    static let groupedBackground = BentoTokens.canvas

    static let surface = BentoTokens.surface

    static let surfaceAlt = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.black.withAlphaComponent(0.05)
    })

    static let elevated = BentoTokens.elevated

    static let canvasTop = BentoTokens.canvas

    static let label = BentoTokens.text

    static let secondary = BentoTokens.secondary

    static let ink = BentoTokens.text

    static let page: CGFloat = 16

    static let cardRadius: CGFloat = BentoTokens.cardRadius

    static let buttonRadius: CGFloat = 10

    static let tap: CGFloat = 44

    static let cardShadow = Color.clear

    static let softShadow = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.black.withAlphaComponent(0.55)
            : UIColor.black.withAlphaComponent(0.10)
    })

    static let largeTitle = Font.system(size: 34, weight: .regular)

    static let title2 = Font.system(size: 22, weight: .semibold)

    static let headline = Font.system(size: 17, weight: .semibold)

    static let callout = Font.system(size: 16, weight: .regular)

    static let footnote = Font.system(size: 13, weight: .regular)

    static let caption = Font.system(size: 12, weight: .regular)

    static let captionStrong = Font.system(size: 12, weight: .semibold)
}
