#if canImport(NinebotDashCore)
import Foundation
import SwiftUI

/// One active GPS preview owner, persisted aggregate only; no coordinates or route history.
@MainActor
final class DashboardTripStore: ObservableObject {
    static let shared = DashboardTripStore()
    private static let key = "polaris.dashboard.trip.v1"
    private let defaults: UserDefaults
    private var accumulator: DashboardTripAccumulator
    private var owner: UUID?
    private var notBefore: Date?
    @Published private(set) var statistics: DashboardTripStatistics

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let decoded = defaults.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(DashboardTripStatistics.self, from: $0)
        }
        let restored = decoded.flatMap { $0.isValid ? $0 : nil } ?? .init()
        statistics = restored
        accumulator = DashboardTripAccumulator(statistics: restored)
    }

    func begin(_ token: UUID, now: Date = Date()) {
        accumulator.pause()
        notBefore = now
        owner = token
    }

    func ingest(_ reading: DashboardGPSReading?, token: UUID, now: Date = Date()) {
        guard owner == token else { return }
        if let reading, let notBefore, reading.observedAt < notBefore { return }
        accumulator.ingest(reading, now: now)
        publish()
    }

    func end(_ token: UUID) {
        guard owner == token else { return }
        accumulator.pause()
        owner = nil
        notBefore = nil
        publish()
    }

    func reset(now: Date = Date()) {
        accumulator.reset()
        notBefore = owner == nil ? nil : now
        publish()
        defaults.removeObject(forKey: Self.key)
    }

    private func publish() {
        guard statistics != accumulator.statistics else { return }
        statistics = accumulator.statistics
        if let data = try? JSONEncoder().encode(statistics) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
#endif
