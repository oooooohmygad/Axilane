#if AXILANE_FULL_RUNTIME
import SwiftUI
import AxilaneInstrumentRuntime

/// Compiled host boundary, not mounted until BLE/projection ownership is reconciled.
@MainActor
struct FullInstrumentRuntimeLink: View {
    let onCarPlay: () -> Void
    @State private var hostBattery = AxilaneHostBatteryFeed()

    var body: some View {
        AxilaneInstrumentRoot(hostBattery: hostBattery, hostProjection: AxilaneProjectionHooks {
            guard let lease = ProjectionSessionGate.shared.acquire(.nativeDashboard) else { return nil }
            return { ProjectionSessionGate.shared.release(lease) }
        }, onCarPlay: onCarPlay)
            .task { @MainActor in
                defer { hostBattery.clear() }
                while !Task.isCancelled {
                    let now = Date()
                    if let sample = DashboardTelemetryAdapter.battery(now: now) {
                        hostBattery.update(source: "Axilane · " + sample.source.rawValue,
                            observedAt: sample.observedAt,
                            soc: sample.socPercent.map { Int($0.rounded()) },
                            voltage: sample.voltageV,
                            dischargeWatts: sample.normalizedPackPower(at: now), now: now)
                    } else {
                        hostBattery.clear()
                    }
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
            }
    }
}
#endif
