import SwiftUI

enum BentoAccent: UInt32 {
    case lavender = 0xA79CF4
    case amber = 0xE5B354
    case lime = 0xD8EE2E
    case pink = 0xF2A6D8
    case sage = 0x97AD7B
    case sky = 0xA8CCF8
    var fill: Color {
        switch self {
        case .lavender: return AppleProColors.adaptive(AppleProPalette.lavender, AppleProPalette.lavenderDark)
        case .amber: return AppleProColors.adaptive(AppleProPalette.amber, AppleProPalette.amberDark)
        case .lime, .sage: return AppleProColors.adaptive(AppleProPalette.sage, AppleProPalette.sageDark)
        case .pink: return AppleProColors.adaptive(AppleProPalette.pink, AppleProPalette.pinkDark)
        case .sky: return AppleProColors.adaptive(AppleProPalette.sky, AppleProPalette.skyDark)
        }
    }
}

struct BentoIconBadge: View {
    let symbol: String
    let accent: BentoAccent
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(BentoTokens.coloredInk)
            .frame(width: 40, height: 40)
            .background(accent.fill, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

/// A new component for future dashboard rows; retains explicit action ownership.
struct BentoActionRow: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let accent: BentoAccent
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                BentoIconBadge(symbol: symbol, accent: accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(BentoTokens.text)
                    if let subtitle {
                        Text(subtitle).font(.footnote).foregroundStyle(BentoTokens.secondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(BentoTokens.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: BentoTokens.controlHeight)
            .padding(BentoTokens.cardInset)
            .appleProCardSurface(radius: BentoTokens.cardRadius)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
