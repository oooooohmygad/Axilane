#if canImport(NinebotDashCore)
import Foundation
import NinebotDashCore

/// Upstream visual effect, restricted to simulated phone preview. Never commands vehicle power.
final class NativeNitroPreview {
    private let engine = NitroBoostEngine()
    private var previous: NitroBoostConfig?

    func apply(to input: TelemetrySnapshot, config: NitroBoostConfig, dt: TimeInterval) -> TelemetrySnapshot {
        var snapshot = input
        guard input.isSimulated else {
            engine.reset()
            previous = nil
            snapshot.nitro = NitroReading()
            return snapshot
        }
        if previous != config {
            engine.reset()
            previous = config
        }
        snapshot.nitro = engine.step(config: config, dt: dt, speedKmh: input.speedKmh,
            vehiclePowerWatts: input.vehiclePowerWatts, longitudinalG: input.longitudinalG,
            batteryNominalVoltage: input.batteryNominalVoltage, batteryVoltageVolts: input.vehicleBatteryVoltage,
            bleConnected: false, factoryNosPercent: nil, factoryNosOpen: nil,
            factoryNosUpdatedUptime: nil, isSimulated: true)
        return snapshot
    }
}

enum NativeNitroPreferences {
    static func load(_ defaults: UserDefaults = .standard) -> NitroBoostConfig {
        let delay = defaults.object(forKey: "polaris.preview.nitroDelay") as? Double ?? NitroBoostConfig.defaultStrobeDelaySec
        return NitroBoostConfig(enabled: defaults.bool(forKey: "polaris.preview.nitroEnabled"),
            mode: NitroTriggerMode.fromRaw(defaults.string(forKey: "polaris.preview.nitroMode")),
            sensitivity: NitroSensitivity.fromRaw(defaults.string(forKey: "polaris.preview.nitroSensitivity")),
            algorithmCooldownEnabled: defaults.object(forKey: "polaris.preview.nitroCooldown") as? Bool ?? true,
            colorPreset: NitroColorPreset.fromRaw(defaults.string(forKey: "polaris.preview.nitroColor")),
            strobeDelaySec: delay.isFinite ? delay : NitroBoostConfig.defaultStrobeDelaySec)
    }
}
#endif
