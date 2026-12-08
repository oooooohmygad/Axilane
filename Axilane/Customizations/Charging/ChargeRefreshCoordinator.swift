import Foundation

/// One in-flight battery refresh per selected vehicle. Cancellation invalidates
/// the old request without allowing its completion to clear a newer flight.
@MainActor
final class AxilaneChargeRefreshCoordinator {
    private var flight: Task<Void, Never>?
    private var vin: String?
    private var generation = 0

    func refresh(vin: String, operation: @escaping @MainActor () async -> Void) async {
        if self.vin == vin, let flight {
            await flight.value
            return
        }
        cancel()
        let token = generation
        self.vin = vin
        let task = Task { await operation() }
        flight = task
        await task.value
        if token == generation {
            flight = nil
            self.vin = nil
        }
    }

    func cancel() {
        generation += 1
        flight?.cancel()
        flight = nil
        vin = nil
    }

    static func interval(charging: Bool) -> UInt64 {
        charging ? 10_000_000_000 : 60_000_000_000
    }
}
