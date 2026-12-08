import SwiftUI

/// Phone-only layout primitives. State, routing and actions stay in their host.
enum AppleProPageLayout {
    static let sectionSpacing: CGFloat = 16
    static let cardSpacing: CGFloat = 10
    static let bottomClearance: CGFloat = 118
}

struct AppleProSectionLabel: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(Theme.label)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle).font(.footnote).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }
}

struct AppleProHeaderControl: View {
    let symbol: String
    var tint: Color = AppleProColors.action
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .background(AppleProColors.surface, in: Circle())
            .overlay { Circle().strokeBorder(AppleProColors.line.opacity(0.5), lineWidth: 0.5) }
    }
}

struct AppleProHeaderButton: View {
    let symbol: String
    let label: String
    var tint: Color = AppleProColors.action
    let action: () -> Void
    var body: some View {
        Button(action: action) { AppleProHeaderControl(symbol: symbol, tint: tint) }
            .buttonStyle(PressableStyle(scale: 0.94, brightness: 0))
            .accessibilityLabel(label)
    }
}

struct AppleProSettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AppleProSectionLabel(title: title)
            AppleCard(padding: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)) {
                VStack(spacing: 0, content: content)
            }
        }
    }
}
