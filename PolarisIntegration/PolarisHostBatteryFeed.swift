// Polaris integration boundary, 2026-12-07. No vehicle protocol or arbitration algorithm.
#if os(iOS)
import Foundation
import NinebotDashCore

/// Transfers one existing host battery sample to the original render pipeline.
/// The producer is MainActor; the reader is the upstream rendering queue.
public final class PolarisHostBatteryFeed: @unchecked Sendable {
    struct Reading {
        let source: String
        let telemetry: BMSTelemetry
    }
    private let lock = NSLock()
    private var reading: Reading?
    public init() {}

    public func update(source: String, observedAt: Date, soc: Int?, voltage: Double?,
                       dischargeWatts: Double?, now: Date = Date(),
                       uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let age = now.timeIntervalSince(observedAt)
        guard age.isFinite, uptime.isFinite, age >= 0, age <= 3, uptime >= age else {
            clear()
            return
        }
        var value = BMSTelemetry()
        value.socPercent = soc.flatMap { (0...100).contains($0) ? $0 : nil }
        value.packVoltageVolts = voltage.flatMap { $0.isFinite && (10...130).contains($0) ? $0 : nil }
        // Keep signed power only when the existing host adapter validated its direction.
        value.dischargePowerWatts = dischargeWatts.flatMap { $0.isFinite && value.packVoltageVolts != nil ? $0 : nil }
        value.lastUpdatedAt = observedAt
        value.lastUpdatedUptime = uptime - age
        guard value.hasValidBatteryData else { clear(); return }
        lock.lock()
        reading = Reading(source: source, telemetry: value)
        lock.unlock()
    }

    public func clear() {
        lock.lock()
        reading = nil
        lock.unlock()
    }

    func read(now: Date, uptime: TimeInterval) -> Reading? {
        lock.lock()
        defer { lock.unlock() }
        guard let reading, let wall = reading.telemetry.lastUpdatedAt,
              let mono = reading.telemetry.lastUpdatedUptime,
              (0...3).contains(now.timeIntervalSince(wall)),
              (0...3).contains(uptime - mono) else { return nil }
        return reading
    }
}
#endif
