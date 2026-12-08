import SwiftUI

/// Color Bento shell with one continuously moving Liquid Glass selection lens.
struct BentoMainTabBar: View {
    let tab: MainTab
    let onSelect: (MainTab) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let itemSpacing: CGFloat = 4
    private var selectionAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86, blendDuration: 0.12)
    }

    var body: some View {
        HStack(spacing: itemSpacing) {
            ForEach(MainTab.allCases) { item in
                let selected = tab == item
                Button {
                    // Animate the navigation chrome only, never the cached page layers.
                    guard !selected else { return }
                    onSelect(item)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: selected ? item.selectedIcon : item.icon)
                            .font(.system(size: 20, weight: selected ? .semibold : .regular))
                            .symbolRenderingMode(.monochrome)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .frame(height: 24)
                            .scaleEffect(selected && !reduceMotion ? 1.045 : 1)
                        Text(item.title)
                            .font(.caption2.weight(selected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? BentoTokens.coloredInk : Color.white.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                    .animation(selectionAnimation, value: selected)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background {
            GeometryReader { proxy in
                let tabs = MainTab.allCases
                let count = CGFloat(tabs.count)
                let width = max(0, (proxy.size.width - itemSpacing * (count - 1)) / count)
                let index = CGFloat(tabs.firstIndex(of: tab) ?? 0)
                selectionLens
                    .frame(width: width, height: proxy.size.height)
                    .offset(x: index * (width + itemSpacing))
                    .animation(selectionAnimation, value: tab)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .padding(6)
        .background(Color(hex: BentoTokens.ink), in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 12, y: 5)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var selectionLens: some View {
        if reduceTransparency {
            Capsule().fill(Color.white)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                // The explicit light material keeps dark Bento labels legible on the black shell.
                Color.clear
                    .glassEffect(.regular.tint(.white.opacity(0.88)), in: Capsule())
                    .environment(\.colorScheme, .light)
            } else {
                legacyLens
            }
            #else
            legacyLens
            #endif
        }
    }

    /// Older OS/SDK fallback: same moving lens geometry, not a claim of native Liquid Glass.
    private var legacyLens: some View {
        Capsule()
            .fill(LinearGradient(colors: [.white, Color.white.opacity(0.88)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Capsule().strokeBorder(.white.opacity(0.8), lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
    }
}
