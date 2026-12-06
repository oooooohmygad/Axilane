import Foundation

/// Read existing stores only. Never registers BLE handlers or starts an extra poll loop.
@MainActor
enum DashboardTelemetryAdapter {
    static func battery(now: Date = Date()) -> DashboardBatterySample? {
        let ble = DeviceBLEManager.shared
        let store = BMSStore.shared
        var bms: DashboardBatterySample?
        if ble.isConnected(.bms), let value = store.realtime, let time = store.dashboardRealtimeObservedAt,
           value.totalVoltage.isFinite, value.totalVoltage > 0 {
            bms = .validated(source: .bms, observedAt: time, soc: Double(value.soc),
                             voltage: value.totalVoltage, current: value.current, power: Double(value.power))
        }
        var meters: [DashboardBatterySample] = []
        func append(_ connected: Bool, _ value: MeterSnapshot?, _ source: DashboardBatterySample.Source) {
            guard connected, let value else { return }
            meters.append(.validated(source: source, observedAt: value.updatedAt, soc: value.soc,
                                     voltage: value.totalVoltage, current: value.current, power: value.power))
        }
        append(ble.isConnected(.meterBlueBabe), BlueBabeMeterStore.shared.snapshot, .blueBabe)
        append(ble.isConnected(.meterZX), ZxMeterStore.shared.meterSnapshot, .zx)
        append(ble.isConnected(.meterDL), DLMeterStore.shared.snapshot, .dl)
        return DashboardBatterySelection.select(bms: bms, meters: meters, now: now)
    }
}
