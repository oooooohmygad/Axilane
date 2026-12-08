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
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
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
                    if connected, let session {
                        let readings = session.controllerReadings(now: timeline.date)
                        HStack(spacing: 8) {
                            AxilaneDeviceSummaryTile(value: format(readings.speed, "%.1f"), unit: "km/h", label: "车速", color: Theme.green)
                            AxilaneDeviceSummaryTile(value: format(readings.voltage, "%.1f"), unit: "V", label: "电压", color: Theme.brand)
                            AxilaneDeviceSummaryTile(value: format(readings.current, "%.1f"), unit: "A", label: "电流", color: Theme.teal)
                            AxilaneDeviceSummaryTile(value: format(readings.power, "%.0f"), unit: "W", label: "功率", color: Theme.orange)
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("控制器")
        }
    }

    private func format(_ value: Double?, _ pattern: String) -> String {
        guard let value, value.isFinite else { return "--" }
        return String(format: pattern, value)
    }
}

/// Native scanner presentation only. The host sheet owns scan exclusivity and handoff.
@MainActor
struct AxilaneControllerDiscoveryPanel<EmptyContent: View>: View {
    @EnvironmentObject private var instrumentRuntime: SharedInstrumentDeviceRuntime
    @Binding var scanning: Bool
    let refreshID: UUID
    let onSelected: () -> Void
    @ViewBuilder let emptyContent: () -> EmptyContent

    @ViewBuilder
    var body: some View {
        if let session = instrumentRuntime.session {
            AxilaneControllerScanPanel(session: session, surface: Theme.surface, ink: Theme.label,
                secondary: Theme.secondary, accent: Theme.brand, icon: DeviceKind.controllerIcon,
                scanning: $scanning, refreshID: refreshID, onSelected: onSelected, emptyContent: emptyContent)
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

/// The single protocol/settings entry uses the same card geometry as compatible battery protocols.
struct AxilaneControllerProtocolEntry: View {
    let disabled: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                Image(systemName: DeviceKind.controllerIcon)
                    .font(.system(size: 19, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(BentoAccent.sage.fill, in: RoundedRectangle(cornerRadius: BentoTokens.controlRadius))
                    .foregroundStyle(BentoTokens.coloredInk)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("控制器").font(Theme.headline).foregroundStyle(Theme.label)
                        Text("品牌协议").font(.caption2.weight(.medium))
                            .foregroundStyle(AppleProColors.selectionInk)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(AppleProColors.selectionFill, in: Capsule())
                    }
                    Text("品牌选择 · 连接设置 · 实时数据与测速校准")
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
        .accessibilityLabel("控制器品牌协议与设置")
    }
}
