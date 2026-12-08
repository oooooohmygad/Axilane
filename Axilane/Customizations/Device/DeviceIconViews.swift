import SwiftUI

/// Unified native SF Symbols treatment; the existing device catalog owns icon identity.
struct AxilaneDeviceCardIcon: View {
    let kind: DeviceKind

    var body: some View {
        Image(systemName: kind.icon)
            .font(.system(size: 20, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(BentoTokens.coloredInk)
            .frame(width: 46, height: 46)
            .background(bentoDeviceAccent(kind).fill,
                        in: RoundedRectangle(cornerRadius: BentoTokens.controlRadius, style: .continuous))
            .accessibilityHidden(true)
    }

    // Presentation only; device classification and scanning remain in the host.
    private func bentoDeviceAccent(_ kind: DeviceKind) -> BentoAccent {
        switch kind {
        case .bms: return .lime
        case .shilanLight: return .sky
        case .charger: return .amber
        case .dianjingMeter: return .lavender
        case .lamp: return .amber
        case .dashcam: return .pink
        case .meterZX, .meterBlueBabe, .meterDL: return .sage
        }
    }
}
