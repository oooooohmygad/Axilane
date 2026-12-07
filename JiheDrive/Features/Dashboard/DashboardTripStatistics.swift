#if canImport(NinebotDashCore)
import Foundation

/// Phone GPS estimate, separate from vehicle/cloud odometer and simulator.
struct DashboardTripStatistics: Codable, Equatable, Sendable {
    private(set) var distanceKm: Double = 0
    private(set) var movingSeconds: TimeInterval = 0
    private(set) var maximumKmh: Double = 0
    var averageKmh: Double { movingSeconds > 0 ? distanceKm * 3600 / movingSeconds : 0 }

    var isValid: Bool {
        distanceKm.isFinite && distanceKm >= 0 && movingSeconds.isFinite && movingSeconds >= 0 &&
        maximumKmh.isFinite && (0...360).contains(maximumKmh) &&
        (movingSeconds > 0 ? averageKmh.isFinite && (0...360.000001).contains(averageKmh) : distanceKm == 0)
    }

    fileprivate mutating func add(distance: Double, duration: TimeInterval, maximum: Double) {
        let nextDistance = distanceKm + distance
        let nextDuration = movingSeconds + duration
        guard nextDistance.isFinite, nextDuration.isFinite else { return }
        distanceKm = nextDistance
        movingSeconds = nextDuration
        maximumKmh = max(maximumKmh, maximum)
    }
}

/// Integrate consecutive valid raw GPS fixes, not render ticks or IMU extrapolation.
/// A segment is counted only when both samples are at least 1 m/s; this conservative
/// moving-time estimate omits start/stop boundaries and slow movement to limit GPS drift.
struct DashboardTripAccumulator {
    private(set) var statistics: DashboardTripStatistics
    private var previous: DashboardGPSReading?
    private var lastAccepted: Date?
    init(statistics: DashboardTripStatistics = .init()) {
        self.statistics = statistics.isValid ? statistics : .init()
    }

    mutating func ingest(_ reading: DashboardGPSReading?, now: Date) {
        guard let reading, reading.speed(at: now) != nil else {
            previous = nil
            return
        }
        guard lastAccepted.map({ reading.observedAt > $0 }) ?? true else { return }
        lastAccepted = reading.observedAt
        defer { previous = reading }
        guard let previous else { return }
        let dt = reading.observedAt.timeIntervalSince(previous.observedAt)
        guard dt > 0, dt <= 3,
              previous.speedMetersPerSecond >= 1, reading.speedMetersPerSecond >= 1 else { return }
        let distance = (previous.speedMetersPerSecond + reading.speedMetersPerSecond) * 0.5 * dt / 1000
        statistics.add(distance: distance, duration: dt,
            maximum: max(previous.speedMetersPerSecond, reading.speedMetersPerSecond) * 3.6)
    }

    mutating func pause() { previous = nil; lastAccepted = nil }
    mutating func reset() { statistics = .init(); pause() }
}
#endif
