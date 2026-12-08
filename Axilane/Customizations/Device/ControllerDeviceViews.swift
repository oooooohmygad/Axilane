import SwiftUI

#if AXILANE_FULL_RUNTIME
import AxilaneInstrumentRuntime

/// Local controller card. The host owns navigation; the native session owns BLE.
@MainActor
struct AxilaneControllerDeviceCard: View {
    @EnvironmentObject private var instrumentRuntime: SharedInstrumentDeviceRuntime
    let onOpenSettings: () -> Void
    let onOpenScan: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let session = instrumentRuntime.session
            let connected = session?.controllerConnected == true
            let active = session?.controllerActive == true
            let remembered = session?.controllerName ?? AxilaneInstrumentSession.savedControllerName
            AppleCard(padding: 14, onTap: {
                if active {
                    onOpenSettings()
                } else {
                    onOpenScan()
                }
            }) {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: DeviceKind.controllerIcon)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(BentoTokens.coloredInk)
                            .frame(width: 46, height: 46)
                            .background(BentoAccent.lavender.fill, in: RoundedRectangle(cornerRadius: BentoTokens.controlRadius, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("控制器").font(Theme.headline).foregroundStyle(Theme.label)
                                if connected { StatusPill(text: "已连接", color: Theme.green, pulsing: true) }
                                else if active { StatusPill(text: "连接中", color: Theme.orange, pulsing: true) }
                            }
                            Text(connected ? (remembered.isEmpty ? (session?.controllerProtocol ?? "控制器") : remembered) : (remembered.isEmpty ? "远驱 / 凌博 / 速牛 / SPD / AUSI / APT" : "上次连接：\(remembered)"))
                                .font(Theme.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if active {
                            Button { session?.disconnectController() } label: {
                                Image(systemName: "xmark.circle").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.secondary)
                            }
                            .buttonStyle(PressableStyle(scale: 0.9, brightness: 0))
                            .accessibilityLabel("断开控制器")
                        }
                        Image(systemName: connected ? "chevron.right" : "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.tertiary)
                    }
                }
            }
            .accessibilityLabel("控制器")
        }
    }
}

/// Native scanner presentation only. The host sheet owns scan exclusivity and handoff.
@MainActor
struct AxilaneControllerDiscoveryPanel: View {
    @EnvironmentObject private var instrumentRuntime: SharedInstrumentDeviceRuntime
    let onSelected: () -> Void

    @ViewBuilder
    var body: some View {
        if let session = instrumentRuntime.session {
            AxilaneControllerScanPanel(session: session, surface: Theme.surface, ink: Theme.label,
                secondary: Theme.secondary, accent: Theme.brand, icon: DeviceKind.controllerIcon,
                onSelected: onSelected)
        } else {
            ProgressView().task { instrumentRuntime.ensureSession() }
        }
    }
}
#endif

/// Shared host-style entry, without dependencies on native runtime types.
struct AxilaneControllerScanEntry: View {
    let visible: Bool
    let disabled: Bool
    let onSelect: () -> Void

    @ViewBuilder
    var body: some View {
        if visible {
            Button(action: onSelect) {
                HStack(spacing: 12) {
                    Image(systemName: DeviceKind.controllerIcon)
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .background(BentoAccent.lavender.fill, in: RoundedRectangle(cornerRadius: BentoTokens.controlRadius))
                        .foregroundStyle(BentoTokens.coloredInk)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("控制器").font(Theme.headline).foregroundStyle(Theme.label)
                        Text("按控制器品牌及原有协议搜索")
                            .font(Theme.caption).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").foregroundStyle(Theme.tertiary)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .disabled(disabled)
        }
    }
}
