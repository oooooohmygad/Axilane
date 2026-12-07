#if AXILANE_FULL_RUNTIME
import SwiftUI
import AxilaneInstrumentRuntime

/// Full native runtime host. Retained by the cached instrument tab after first entry.
@MainActor
struct FullInstrumentRuntimeLink: View {
    let hostVisible: Bool
    let onCarPlay: () -> Void
    @EnvironmentObject private var model: AppModel
    @State private var hostBattery = AxilaneHostBatteryFeed()

    var body: some View {
        AxilaneInstrumentRoot(hostBattery: hostBattery, hostProjection: AxilaneProjectionHooks {
            guard let lease = ProjectionSessionGate.shared.acquire(.nativeDashboard) else { return nil }
            return { ProjectionSessionGate.shared.release(lease) }
        }, hostBLE: AxilaneBLEHooks(acquire: { id, owner in
            InstrumentPeripheralOwnership.shared.acquire(id, owner: owner)
        }, release: { id, owner in
            InstrumentPeripheralOwnership.shared.release(id, owner: owner)
        }, releaseAll: { owner in
            InstrumentPeripheralOwnership.shared.releaseAll(owner: owner)
        }), hostSessionActive: { [weak model] in model?.isLoggedIn == true }, hostVisible: hostVisible, onCarPlay: onCarPlay)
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
