import Foundation

/// Independent integration contract. All values retain their source and observation time.
/// Current/power retain upstream sign convention until hardware normalization is validated.
struct DashboardBatterySample: Equatable {
    enum Source: String, Equatable {
        case bms, blueBabe, zx, dl
    }
    let source: Source
    let observedAt: Date
    let socPercent: Double?
    let voltageV: Double?
    let currentA: Double?
    let powerW: Double?

    func isFresh(at now: Date, maxAge: TimeInterval = 8) -> Bool {
        let age = now.timeIntervalSince(observedAt)
        return age >= 0 && age <= maxAge
    }

    static func validated(source: Source, observedAt: Date, soc: Double?, voltage: Double?,
                          current: Double?, power: Double?) -> Self {
        func finite(_ value: Double?) -> Double? {
            guard let value, value.isFinite else { return nil }
            return value
        }
        let s = finite(soc).flatMap { (0...100).contains($0) ? $0 : nil }
        let v = finite(voltage).flatMap { $0 > 0 ? $0 : nil }
        return Self(source: source, observedAt: observedAt, socPercent: s,
                    voltageV: v, currentA: finite(current), powerW: finite(power))
    }

    var hasAnyValue: Bool {
        socPercent != nil || voltageV != nil || currentA != nil || powerW != nil
    }
}

/// BMS first, then newest connected and fresh meter. No cross-device field mixing.
enum DashboardBatterySelection {
    static func select(bms: DashboardBatterySample?, meters: [DashboardBatterySample],
                       now: Date = Date()) -> DashboardBatterySample? {
        if let bms, bms.source == .bms, bms.isFresh(at: now), bms.hasAnyValue { return bms }
        return meters.filter { $0.source != .bms && $0.isFresh(at: now) && $0.hasAnyValue }
            .sorted {
                if $0.observedAt != $1.observedAt { return $0.observedAt > $1.observedAt }
                return $0.source.rawValue < $1.source.rawValue
            }.first
    }
}
