import SwiftUI

/// Shared filter chrome. Selection and actions remain entirely in the caller.
struct AppleProSelectionStyle: ViewModifier {
    let selected: Bool
    func body(content: Content) -> some View {
        content
            .foregroundStyle(selected ? AppleProColors.selectionInk : Theme.secondary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(selected ? AppleProColors.selectionFill : AppleProColors.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(AppleProColors.line.opacity(selected ? 0 : 0.5), lineWidth: 0.5)
            }
    }
}

extension View {
    func appleProSelection(_ selected: Bool) -> some View {
        modifier(AppleProSelectionStyle(selected: selected))
    }
}
