import SwiftUI

/// Apple Pro adaptive shell with one continuously moving Liquid Glass selection lens.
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
                    .foregroundStyle(selected ? AppleProColors.selectionInk : AppleProColors.secondary)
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
        .background { navigationShell }
        .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var selectionLens: some View {
        if reduceTransparency {
            Capsule().fill(AppleProColors.selectionFill)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                Color.clear
                    .glassEffect(.regular.tint(AppleProColors.selectionFill), in: Capsule())
            } else {
                legacyLens
            }
            #else
            legacyLens
            #endif
        }
    }

    @ViewBuilder
    private var navigationShell: some View {
        if reduceTransparency {
            Capsule().fill(AppleProColors.surface)
                .overlay { Capsule().strokeBorder(AppleProColors.line, lineWidth: 0.5) }
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: Capsule())
            } else {
                legacyShell
            }
            #else
            legacyShell
            #endif
        }
    }

    private var legacyShell: some View {
        Capsule().fill(.regularMaterial)
            .overlay { Capsule().strokeBorder(AppleProColors.line.opacity(0.8), lineWidth: 0.5) }
    }

    /// Older OS fallback, same geometry without native glass.
    private var legacyLens: some View {
        Capsule().fill(AppleProColors.selectionFill)
    }
}
