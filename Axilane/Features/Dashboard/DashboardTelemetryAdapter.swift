import Foundation

/// Read existing stores only. Never registers BLE handlers or starts an extra poll loop.
@MainActor
enum DashboardTelemetryAdapter {
    static func battery(now: Date = Date()) -> DashboardBatterySample? {
        let ble = DeviceBLEManager.shared
        let store = BMSStore.shared
        var bms: DashboardBatterySample?
        if ble.isConnected(.bms), let value = currentBMSRealtime(now: now), let time = store.dashboardRealtimeObservedAt,
           value.totalVoltage.isFinite, value.totalVoltage > 0 {
            bms = .validated(source: .bms, observedAt: time, soc: Double(value.soc),
                             voltage: value.totalVoltage, current: value.current, power: Double(value.power), flow: bmsFlow(value))
        }
        var meters: [DashboardBatterySample] = []
        func append(_ connected: Bool, _ value: MeterSnapshot?, _ source: DashboardBatterySample.Source,
                    flow: DashboardBatterySample.Flow = .unknown) {
            guard connected, let value else { return }
            meters.append(.validated(source: source, observedAt: value.updatedAt, soc: value.soc,
                                     voltage: value.totalVoltage, current: value.current, power: value.power, flow: flow))
        }
        let blue = BlueBabeMeterStore.shared.snapshot
        let blueFlow: DashboardBatterySample.Flow
        switch blue?.statusText {
        case "充电": blueFlow = .charging
        case "放电": blueFlow = .discharging
        case "空载": blueFlow = .idle
        default: blueFlow = .unknown
        }
        append(ble.isConnected(.meterBlueBabe), blue, .blueBabe, flow: blueFlow)
        let zx = ZxMeterStore.shared.meterSnapshot
        let zxFlow: DashboardBatterySample.Flow
        if let raw = ZxMeterStore.shared.snapshot, raw.commOnline,
           raw.chargeCurrent.isFinite, raw.dischargeCurrent.isFinite {
            if raw.isCharging && raw.chargeCurrent > 0.1 && raw.dischargeCurrent <= 0.1 { zxFlow = .charging }
            else if !raw.isCharging && raw.dischargeCurrent > 0.1 && raw.chargeCurrent <= 0.1 { zxFlow = .discharging }
            else if !raw.isCharging && raw.chargeCurrent <= 0.1 && raw.dischargeCurrent <= 0.1 { zxFlow = .idle }
            else { zxFlow = .unknown }
        } else { zxFlow = .unknown }
        append(ble.isConnected(.meterZX), zx, .zx, flow: zxFlow)
        append(ble.isConnected(.meterDL), DLMeterStore.shared.snapshot, .dl)
        return DashboardBatterySelection.select(bms: bms, meters: meters, now: now)
    }

    /// Only CarPlay falls back to the native BMS client. The dashboard's host
    /// battery feed stays acyclic and never reads back its own native client.
    static func projectionBattery(now: Date = Date()) -> DashboardBatterySample? {
        if let sample = battery(now: now) { return sample }
        #if AXILANE_FULL_RUNTIME
        if let value = SharedInstrumentDeviceRuntime.active?.session?.nativeBatteryReadings(now: now) {
            let sample = DashboardBatterySample.validated(source: .nativeBMS, observedAt: value.observedAt,
                soc: value.soc.map(Double.init), voltage: value.voltage, current: value.current,
                power: value.power)
            if sample.hasAnyValue { return sample }
        }
        #endif
        return nil
    }

    static func projectionController(now: Date = Date()) -> DashboardControllerProjectionSample? {
        #if AXILANE_FULL_RUNTIME
        if let value = SharedInstrumentDeviceRuntime.active?.session?.controllerReadings(now: now) {
            let sample = DashboardControllerProjectionSample(speedKmh: value.speed, powerW: value.power)
            if sample.hasAnyValue { return sample }
        }
        #endif
        return nil
    }

    /// Details from the same selected source only, no mixing across devices.
    static func projectionBatteryDetails(for sample: DashboardBatterySample?) -> BMSRealtime? {
        switch sample?.source {
        case .bms:
            guard let sample, sample.observedAt == BMSStore.shared.dashboardRealtimeObservedAt else { return nil }
            return currentBMSRealtime(now: Date())
        case .zx: return ZxMeterStore.shared.meterSnapshot?.asRealtime
        case .blueBabe: return BlueBabeMeterStore.shared.snapshot?.asRealtime
        case .dl: return DLMeterStore.shared.snapshot?.asRealtime
        case .nativeBMS, nil: return nil
        }
    }

    private static func currentBMSRealtime(now: Date) -> BMSRealtime? {
        let store = BMSStore.shared
        let ble = DeviceBLEManager.shared
        guard ble.isConnected(.bms) else { return nil }
        // Check both sides of a brand transition: neither a previous Huangjin
        // sample nor a previous generic BMS sample may leak into a new HJ session.
        if store.brand == .huangjin || ble.connectedDevice(for: .bms)?.bmsBrand == .huangjin {
            return store.freshHuangjinRealtime(at: now)
        }
        return store.realtime
    }

    private static func bmsFlow(_ value: BMSRealtime) -> DashboardBatterySample.Flow {
        // Only explicit protocol state fields. Daly derives state from current sign;
        // JBD/JK do not expose a reliable direction label in this base parser.
        switch value.brand {
        case .ant:
            switch value.state { case 2: return .charging; case 4: return .discharging; default: return .unknown }
        case .yanyang:
            switch value.state { case 1: return .charging; case 2: return .discharging; default: return .unknown }
        default: return .unknown
        }
    }
}
