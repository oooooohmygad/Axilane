import Foundation

/// Independent integration contract. All values retain their source and observation time.
/// Current/power retain upstream sign convention until hardware normalization is validated.
struct DashboardBatterySample: Equatable {
    enum Source: String, Equatable {
        case bms, blueBabe, zx, dl, nativeBMS
    }
    enum Flow: String, Equatable { case unknown, idle, charging, discharging }
    let source: Source
    let observedAt: Date
    let socPercent: Double?
    let voltageV: Double?
    let currentA: Double?
    let powerW: Double?
    let flow: Flow

    func isFresh(at now: Date, maxAge: TimeInterval = 8) -> Bool {
        let age = now.timeIntervalSince(observedAt)
        return age >= 0 && age <= maxAge
    }

    static func validated(source: Source, observedAt: Date, soc: Double?, voltage: Double?,
                          current: Double?, power: Double?, flow: Flow = .unknown) -> Self {
        func finite(_ value: Double?) -> Double? {
            guard let value, value.isFinite else { return nil }
            return value
        }
        let s = finite(soc).flatMap { (0...100).contains($0) ? $0 : nil }
        let v = finite(voltage).flatMap { $0 > 0 ? $0 : nil }
        return Self(source: source, observedAt: observedAt, socPercent: s,
                    voltageV: v, currentA: finite(current), powerW: finite(power), flow: flow)
    }

    var hasAnyValue: Bool {
        socPercent != nil || voltageV != nil || currentA != nil || powerW != nil
    }
}

/// A fresh timestamp alone cannot authenticate a sample after a physical reconnect.
enum DashboardBatterySessionFreshness {
    static func accepts(attached: UUID?, connected: UUID?, observedAt: Date?,
                        now: Date, maxAge: TimeInterval = 8) -> Bool {
        guard let attached, attached == connected, let observedAt else { return false }
        return (0...maxAge).contains(now.timeIntervalSince(observedAt))
    }
}

/// BMS first, then newest connected and fresh meter. No cross-device field mixing.
enum DashboardBatterySelection {
    static func select(bms: DashboardBatterySample?, meters: [DashboardBatterySample],
                       now: Date = Date(), maxAge: TimeInterval = 8) -> DashboardBatterySample? {
        if let bms, bms.source == .bms, bms.isFresh(at: now, maxAge: maxAge), bms.hasAnyValue { return bms }
        var best: DashboardBatterySample?
        for meter in meters where meter.source != .bms && meter.isFresh(at: now, maxAge: maxAge) && meter.hasAnyValue {
            if let current = best {
                if meter.observedAt < current.observedAt { continue }
                if meter.observedAt == current.observedAt && meter.source.rawValue >= current.source.rawValue { continue }
            }
            best = meter
        }
        return best
    }
}

extension DashboardBatterySample {
    /// Battery terminal power, not measured motor output or regenerative braking.
    /// Explicit state plus a coherent same-frame V/I/P required. No cross-device
    /// interpolation. Keep raw values independent from this derived convention.
    func normalizedPackPower(at now: Date, maxAge: TimeInterval = 3) -> Double? {
        guard isFresh(at: now, maxAge: maxAge),
              let v = voltageV, (10...320).contains(v),
              let i = currentA, abs(i) <= 1500,
              let p = powerW, abs(p) <= 480_000 else { return nil }
        let product = v * i
        guard abs(abs(product) - abs(p)) <= max(20, abs(product) * 0.15),
              abs(product) <= 20 || abs(p) <= 20 || (product > 0) == (p > 0) else { return nil }
        switch flow {
        case .unknown: return nil
        case .idle: return abs(i) <= 0.1 && abs(p) <= 20 ? 0 : nil
        case .charging: return abs(i) > 0.1 && abs(p) > 0 ? -abs(p) : nil
        case .discharging: return abs(i) > 0.1 && abs(p) > 0 ? abs(p) : nil
        }
    }
}


/// Controller readings are distinct from battery terminal power.
struct DashboardControllerProjectionSample: Equatable {
    let speedKmh: Double?
    let powerW: Double?
    var hasAnyValue: Bool { speedKmh != nil || powerW != nil }
}

/// Pixel-visible HUD content, independent of raw measurement noise and timestamps.
/// A nil line is hidden; an empty or placeholder line remains visible.
struct DashboardOverlayContentIdentity: Equatable {
    let connected: Bool
    let status: String
    let accent: String
    let showsSOC: Bool
    let soc: Int?
    let metrics: String?
    let controller: String?
    let footer: String?
}

/// Identity of one browser preview JPEG, including the overlay and requested quality.
/// Video frame number alone is insufficient: a stationary video can have a live HUD.
struct DashboardPreviewJPEGIdentity: Equatable {
    let frame: Int
    let overlayRevision: UUID?
    let quality: Double
}

/// One nonzero opaque ticket per encoder submission. Access under the encoder condition lock.
/// Invalidation and late callbacks cannot complete a later submission.
struct DashboardEncodeTickets {
    private var sequence: UInt = 0
    private(set) var active: UInt?

    mutating func begin() -> UInt {
        sequence &+= 1
        if sequence == 0 { sequence = 1 }
        active = sequence
        return sequence
    }

    func accepts(_ ticket: UInt) -> Bool { active == ticket }

    mutating func cancel() { active = nil }
}

/// Queue accounting counts actual queued/running work, including retired generations.
/// The caller serializes admission, enqueue, reset and completion under one lock.
struct DashboardDecodeBacklog {
    let limit: Int
    private(set) var pending = 0
    private(set) var generation: UInt = 0
    private(set) var needsKeyframe = false

    mutating func admit(isKeyframe: () -> Bool) -> UInt? {
        guard pending < limit else {
            needsKeyframe = true
            return nil
        }
        if needsKeyframe {
            guard isKeyframe() else { return nil }
            needsKeyframe = false
        }
        pending += 1
        return generation
    }

    func accepts(_ value: UInt) -> Bool { generation == value }

    mutating func finish() {
        precondition(pending > 0, "Unbalanced decoder queue completion")
        pending -= 1
    }

    mutating func reset() {
        generation &+= 1
        // Old queued jobs still occupy capacity until they actually exit.
        needsKeyframe = false
    }
}

/// Deduplicate host relay writes, not sensor observations. A new timestamp with
/// unchanged numeric values is still a new observation and refreshes validity.
/// A transition to nil must clear the previous sample.
struct DashboardBatteryRelay {
    private var previous: DashboardBatterySample?
    private var initialized = false

    mutating func shouldRelay(_ sample: DashboardBatterySample?) -> Bool {
        guard !initialized || previous != sample else { return false }
        previous = sample
        initialized = true
        return true
    }

    mutating func reset() {
        previous = nil
        initialized = false
    }
}
