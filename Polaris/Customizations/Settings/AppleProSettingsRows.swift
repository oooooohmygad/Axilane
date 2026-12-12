import SwiftUI

/// A single settings row presentation, shared by links and bound controls.
/// The host still owns the toggle binding, route and action closures.
struct AppleProSettingsRow<Trailing: View>: View {
    let title: String
    let subtitle: String
    let symbol: String
    var accent: Color = AppleProColors.action
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(accent)
                .frame(width: 36, height: 36)
                .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body).foregroundStyle(Theme.label)
                Text(subtitle).font(.footnote).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 6)
            trailing()
        }
        .frame(minHeight: 52)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

struct AppleProSettingsLink: View {
    let title: String
    let subtitle: String
    let symbol: String
    var accent: Color = AppleProColors.action
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            AppleProSettingsRow(title: title, subtitle: subtitle, symbol: symbol, accent: accent) {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
        .accessibilityElement(children: .combine)
    }
}
