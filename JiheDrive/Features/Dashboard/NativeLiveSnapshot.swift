#if canImport(NinebotDashCore)
import Foundation
import NinebotDashCore

/// GPS-only foreground evaluation. No invented speed or battery readings.
struct DashboardGPSReading: Sendable {
    let observedAt: Date
    let speedMetersPerSecond: Double
    let horizontalAccuracy: Double
    let speedAccuracy: Double

    func speed(at now: Date) -> Double? {
        let age = now.timeIntervalSince(observedAt)
        guard age >= 0, age <= 3,
              horizontalAccuracy.isFinite, (0...50).contains(horizontalAccuracy),
              speedAccuracy.isFinite, (0...3).contains(speedAccuracy),
              speedMetersPerSecond.isFinite, (0...100).contains(speedMetersPerSecond)
        else { return nil }
        return speedMetersPerSecond * 3.6
    }
}

enum NativeLiveSnapshot {
    static func make(gps: DashboardGPSReading?, battery: DashboardBatterySample?,
                     now: Date = Date(), estimate: NativeSpeedFusion.Estimate? = nil,
                     trip: DashboardTripStatistics? = nil,
                     previewPackDischarge: Bool = false) -> TelemetrySnapshot? {
        guard let gps, let speed = gps.speed(at: now) else { return nil }
        let freshBattery = battery.flatMap { $0.isFresh(at: now) ? $0 : nil }
        let soc = freshBattery?.socPercent.flatMap { value -> Int? in
            guard value.isFinite, (0...100).contains(value) else { return nil }
            return Int(value.rounded())
        }
        let source: BatterySourceKind
        if let freshBattery, soc != nil || freshBattery.voltageV != nil {
            source = freshBattery.source == .bms ? .smartBMS : .vehicleBLE
        } else {
            source = .none
        }
        // Phone trip aggregates are measured independently; no vehicle odometer or invented power.
        let stats = trip.flatMap { $0.isValid ? $0 : nil } ?? .init()
        let fused = estimate.flatMap { $0.speedKmh.isFinite && (0...360).contains($0.speedKmh) && $0.forwardG.isFinite ? $0 : nil }
        // Only the explicitly selected power preview may show validated positive pack draw.
        // Negative battery power cannot be represented as regenerative braking without evidence.
        let packPower = previewPackDischarge ? freshBattery?.normalizedPackPower(at: now).flatMap { $0 >= 0 ? $0 : nil } : nil
        if previewPackDischarge && packPower == nil { return nil }
        return TelemetrySnapshot(speedKmh: fused?.speedKmh ?? speed,
            maxSpeedKmh: stats.maximumKmh, avgSpeedKmh: stats.averageKmh,
            tripDistanceKm: stats.distanceKm, tripDurationSec: stats.movingSeconds,
            gpsAccuracyMeters: gps.horizontalAccuracy,
            hasGPSFix: true, longitudinalG: fused?.forwardG ?? 0, telemetrySource: .gpsIMU,
            vehiclePowerWatts: packPower, vehicleBatteryPercent: soc,
            vehicleBatteryVoltage: freshBattery?.voltageV, batterySourceKind: source,
            batteryIsEstimated: false, bleConnected: freshBattery != nil,
            timestamp: now, isSimulated: false, dashboardConnected: false)
    }
}
#endif
