import SwiftUI

/// Real content stays on solid surfaces; reserve glass for navigation chrome.
struct AppleProCardSurface: ViewModifier {
    var tint: Color?
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(tint ?? AppleProColors.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(AppleProColors.line.opacity(0.50), lineWidth: 0.5)
                }
        }
    }
}

extension View {
    func appleProCardSurface(tint: Color? = nil, radius: CGFloat = 20) -> some View {
        modifier(AppleProCardSurface(tint: tint, radius: radius))
    }
}
