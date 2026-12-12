import SwiftUI

/// Shared phone detail composition. No store ownership, polling, commands or routing.
struct AppleProDeviceDetailStack<Content: View>: View {
    var bottom: CGFloat = 48
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: AppleProPageLayout.sectionSpacing, content: content)
            .padding(.horizontal, Theme.page)
            .padding(.top, 8)
            .padding(.bottom, bottom)
    }
}

/// In-page section hierarchy; never duplicates device name or connection status.
struct AppleProDeviceSection: View {
    let title: String
    var body: some View {
        AppleProSectionLabel(title: title)
    }
}
