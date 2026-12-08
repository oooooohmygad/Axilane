import Foundation

/// Convert the existing captured reading into the host BMS model. No BLE ownership,
/// polling, persistence or direction inference belongs in this mapping.
enum AxilaneHuangjinTelemetryAdapter {
    static func snapshot(_ value: HuangjinProtocol.Reading) -> BMSRealtime {
        var snap = BMSRealtime()
        snap.brand = .huangjin
        snap.totalVoltage = value.voltage
        snap.current = value.current
        snap.power = Int((value.voltage * value.current).rounded())
        snap.soc = value.soc
        snap.remainingCapacity = value.remaining
        snap.physicalCapacity = value.capacity
        snap.cycleCount = value.cycles
        snap.cellCount = value.cellCount
        snap.cellVoltages = value.cells
        snap.temperatures = value.temperatures
        snap.temperatureCount = value.temperatures.count
        snap.chargeMOS = value.mos & 1 != 0 ? 1 : 0
        snap.dischargeMOS = value.mos & 2 != 0 ? 1 : 0
        snap.balanceState = value.balance != 0 ? 1 : 0
        snap.protectFlags = UInt64(value.protection)
        snap.protectNames = (0..<16).filter { value.protection & (UInt16(1) << $0) != 0 }.map { "保护位 \($0)" }
        snap.batteryTypeLabel = "黄金锂电 · 固件 " + value.firmware
        snap.flowOverride = "方向待确认"
        if let high = value.cells.max(), let low = value.cells.min() {
            snap.highestCell = high
            snap.lowestCell = low
            snap.voltageDiff = high - low
            snap.averageCell = value.cells.reduce(0, +) / Double(value.cells.count)
            snap.highestCellIndex = UInt16((value.cells.firstIndex(of: high) ?? 0) + 1)
            snap.lowestCellIndex = UInt16((value.cells.firstIndex(of: low) ?? 0) + 1)
        }
        return snap
    }
}
