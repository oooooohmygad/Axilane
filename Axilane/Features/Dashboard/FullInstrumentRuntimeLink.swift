#if AXILANE_FULL_RUNTIME
import SwiftUI
import AxilaneInstrumentRuntime

/// One native controller/transport/pipeline per authenticated MainTabView.
@MainActor
final class SharedInstrumentDeviceRuntime: ObservableObject {
    @Published private(set) var session: AxilaneInstrumentSession?
    private let hostBattery = AxilaneHostBatteryFeed()
    private var batteryRelay = DashboardBatteryRelay()
    static weak var active: SharedInstrumentDeviceRuntime?

    func ensureSession() {
        guard session == nil else { return }
        batteryRelay.reset()
        Self.active = self
        session = AxilaneInstrumentSession(hostBattery: hostBattery, hostProjection: AxilaneProjectionHooks {
            guard let lease = ProjectionSessionGate.shared.acquire(.nativeDashboard) else { return nil }
            return { ProjectionSessionGate.shared.release(lease) }
        }, hostBLE: AxilaneBLEHooks(acquire: { id, owner in
            InstrumentPeripheralOwnership.shared.acquire(id, owner: owner)
        }, acquireBattery: { id, owner in
            InstrumentPeripheralOwnership.shared.acquire(id, owner: owner, battery: true)
        }, release: { id, owner in
            InstrumentPeripheralOwnership.shared.release(id, owner: owner)
        }, releaseAll: { owner in
            InstrumentPeripheralOwnership.shared.releaseAll(owner: owner)
        }))
    }

    func forgetControllerConnection() {
        if let session {
            session.forgetController()
        } else {
            AxilaneInstrumentSession.forgetStoredController()
        }
    }

    func pump() async {
        defer { shutdown() }
        // 开机自动回连上次控制器，与保护板等设备保持一致。
        // 扫描页里「选中设备即连接」仍然保留，两条路径互不冲突：
        // 这里只负责恢复已配置过的控制器，扫描页负责首次或换机连接。
        if DeviceBLEManager.autoReconnectEnabled, AxilaneInstrumentSession.canReconnectSavedController {
            ensureSession()
            session?.reconnectSavedController()
        }
        while !Task.isCancelled {
            if session != nil {
                let now = Date()
                let sample = DashboardTelemetryAdapter.battery(now: now)
                // Preserve the 250ms freshness check, but do not replace identical
                // readings or extend their original monotonic observation time.
                if batteryRelay.shouldRelay(sample) {
                    if let sample {
                        hostBattery.update(source: "POLARIS · " + sample.source.rawValue,
                            observedAt: sample.observedAt,
                            soc: sample.socPercent.map { Int($0.rounded()) },
                            voltage: sample.voltageV,
                            dischargeWatts: sample.normalizedPackPower(at: now), now: now)
                    } else {
                        hostBattery.clear()
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    func shutdown() {
        session?.shutdown()
        session = nil
        hostBattery.clear()
        batteryRelay.reset()
        if Self.active === self { Self.active = nil }
    }
}

@MainActor
struct FullInstrumentRuntimeLink: View {
    let hostVisible: Bool
    let onCarPlay: () -> Void
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var runtime: SharedInstrumentDeviceRuntime

    var body: some View {
        Group {
            if let session = runtime.session {
                AxilaneInstrumentRoot(session: session,
                    hostSessionActive: { [weak model] in model?.isLoggedIn == true },
                    hostVisible: hostVisible, onCarPlay: onCarPlay)
            } else {
                ProgressView().task { if model.isLoggedIn { runtime.ensureSession() } }
            }
        }
    }
}
#endif
