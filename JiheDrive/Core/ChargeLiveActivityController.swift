import Foundation
import ActivityKit

#if !WIDGET_EXTENSION
enum ChargeLiveActivityController {
    /// 上次写入灵动岛的指纹，避免无变化空刷被系统节流
    private static var lastFingerprint = ""
    /// 稳定充满时刻：按剩余分钟重算时若偏差不大则沿用，倒计时才不会每拍跳变
    private static var pinnedEndTime: Date?
    private static var pinnedMinutes: Int?
    private static var pinnedVin: String?

    static func sync(vehicle: Vehicle, battery: BatteryInfo?) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let liveBattery = battery.flatMap { $0.id.hasPrefix("vehicle-") ? nil : $0 }
        let charging = liveBattery?.isLiveCharging == true
        let soc = min(max(liveBattery?.level ?? 0, 0), 100)
        let range = liveBattery?.rangeKm ?? vehicle.rangeKm
        let eta = etaText(battery: charging ? liveBattery : nil, charging: charging)
        let batteryName = {
            let name = liveBattery?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return name.isEmpty ? "动力电池" : name
        }()
        let powerWatts = liveBattery?.power ?? {
            guard let amps = liveBattery?.current, let volts = liveBattery?.voltage, volts > 0 else { return nil }
            return abs(amps) * volts
        }()
        let vin = vehicle.vinNo
        let chargeEndTime = resolveChargeEndTime(
            vin: vin,
            charging: charging,
            minutes: liveBattery?.chargeMinutes
        )
        let state = ChargeActivityAttributes.ContentState(
            soc: soc,
            rangeKm: range,
            charging: charging,
            etaText: eta,
            chargeEndTime: chargeEndTime,
            vehicleName: vehicle.name,
            batteryName: batteryName,
            currentAmps: liveBattery?.current,
            powerWatts: powerWatts,
            updatedAt: Date()
        )
        let stale = Date().addingTimeInterval(45 * 60)
        let content = ActivityContent(state: state, staleDate: stale)

        for leftover in Activity<ChargeActivityAttributes>.activities where leftover.attributes.vin != vin {
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }
        let existing = Activity<ChargeActivityAttributes>.activities.filter { $0.attributes.vin == vin }
        if charging {
            let ampsKey = Int(((liveBattery?.current ?? 0) * 10).rounded())
            let powerKey = Int((powerWatts ?? 0).rounded())
            let fingerprint = "\(vin)|\(soc)|\(range)|\(ampsKey)|\(powerKey)|\(eta)|\(chargeEndTime?.timeIntervalSince1970 ?? 0)"
            if let activity = existing.first {
                // 数值没变就不刷，留给 ActivityKit 配额给真正变化
                if fingerprint == lastFingerprint { return }
                lastFingerprint = fingerprint
                Task { await activity.update(content) }
            } else {
                lastFingerprint = fingerprint
                let attributes = ChargeActivityAttributes(vin: vin)
                _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
            }
        } else {
            lastFingerprint = ""
            pinnedEndTime = nil
            pinnedMinutes = nil
            pinnedVin = nil
            for activity in Activity<ChargeActivityAttributes>.activities {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }
    }

    /// 剩余分钟变化 ≤1 或推算终点与钉住值差 <90s 时沿用旧终点，避免每次 sync 重置倒计时。
    private static func resolveChargeEndTime(vin: String, charging: Bool, minutes: Int?) -> Date? {
        guard charging, let minutes, minutes > 0 else {
            pinnedEndTime = nil
            pinnedMinutes = nil
            pinnedVin = nil
            return nil
        }
        let proposed = Date().addingTimeInterval(TimeInterval(minutes) * 60)
        if pinnedVin == vin,
           let pinned = pinnedEndTime,
           let oldMinutes = pinnedMinutes,
           abs(oldMinutes - minutes) <= 1,
           abs(pinned.timeIntervalSince(proposed)) < 90 {
            return pinned
        }
        pinnedVin = vin
        pinnedMinutes = minutes
        pinnedEndTime = proposed
        return proposed
    }

    private static func etaText(battery: BatteryInfo?, charging: Bool) -> String {
        guard charging else { return "未充电" }
        if let text = battery?.etaFullText, !text.isEmpty { return text }
        if let text = battery?.chargeTimeString, !text.isEmpty { return text }
        if let text = battery?.fullChargeText, !text.isEmpty { return text }
        if let minutes = battery?.chargeMinutes {
            return "约 \(minutes) 分钟"
        }
        return "充电中"
    }
}
#endif
