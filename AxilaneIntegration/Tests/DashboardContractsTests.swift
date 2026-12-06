import Foundation

@main
struct DashboardContractsTests {
    static func main() {
        let now = Date(timeIntervalSince1970: 100)
        func sample(_ source: DashboardBatterySample.Source, _ age: Double,
                    _ soc: Double? = 50) -> DashboardBatterySample {
            .validated(source: source, observedAt: now.addingTimeInterval(-age),
                       soc: soc, voltage: 72, current: -12, power: -864)
        }
        let old = sample(.bms, 9)
        let fresh = sample(.bms, 1)
        let zx = sample(.zx, 2)
        let dl = sample(.dl, 0)
        precondition(DashboardBatterySelection.select(bms: fresh, meters: [zx, dl], now: now) == fresh)
        precondition(DashboardBatterySelection.select(bms: old, meters: [zx, dl], now: now) == dl)
        precondition(DashboardBatterySelection.select(bms: old, meters: [sample(.zx, 9)], now: now) == nil)
        precondition(DashboardBatterySelection.select(bms: sample(.bms, -1), meters: [], now: now) == nil)
        let invalid = DashboardBatterySample.validated(source: .zx, observedAt: now, soc: 101,
                                                       voltage: 0, current: .nan, power: nil)
        precondition(!invalid.hasAnyValue)
        precondition(sample(.dl, 0, 0).socPercent == 0)
        precondition(DashboardBatterySelection.select(bms: nil, meters: [invalid], now: now) == nil)
        let gate = ProjectionSessionGate()
        guard let first = gate.acquire(.carPlay) else { fatalError("first lease denied") }
        precondition(gate.acquire(.nativeDashboard) == nil)
        precondition(gate.acquire(.carPlay) == nil)
        precondition(gate.release(first))
        guard let second = gate.acquire(.nativeDashboard) else { fatalError("second lease denied") }
        precondition(!gate.release(first))
        precondition(gate.owner == .nativeDashboard)
        precondition(gate.release(second))
        precondition(gate.owner == nil)
        print("Dashboard battery selection and projection lease tests passed")
    }
}
