import Foundation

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
