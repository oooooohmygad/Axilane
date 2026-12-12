import Foundation
import ActivityKit

#if !WIDGET_EXTENSION
@MainActor
enum PolarisChargeLiveActivityController {
    /// 去重：SOC/功率等关键字段没变就不推 ActivityKit，加快节拍后避免被系统限流
    private static var lastPushKey = ""
    private static var lastPushAt = Date.distantPast
    private static var lastObservationMarker: String?

    static func endAll() {
        lastPushKey = ""
        lastPushAt = .distantPast
        lastObservationMarker = nil
        for activity in Activity<ChargeActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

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
        // 充满时间点：chargeMinutes 可用时换算，灵动岛倒计时自走
        let chargeEndTime: Date? = {
            guard charging, let minutes = liveBattery?.chargeMinutes, minutes > 0 else { return nil }
            return Date().addingTimeInterval(TimeInterval(minutes) * 60)
        }()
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
        let stale = Date().addingTimeInterval(90)
        let content = ActivityContent(state: state, staleDate: stale)

        let vin = vehicle.vinNo
        for leftover in Activity<ChargeActivityAttributes>.activities where leftover.attributes.vin != vin {
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }
        let existing = Activity<ChargeActivityAttributes>.activities.filter { $0.attributes.vin == vin }
        if charging {
            let ampsKey = liveBattery?.current.map { String(format: "%.1f", $0) } ?? "--"
            let powerKey = powerWatts.map { String(format: "%.0f", $0) } ?? "--"
            let pushKey = "\(vin)|\(soc)|\(range)|\(eta)|\(ampsKey)|\(powerKey)|\(charging)"
            // A repeated explicit cloud timestamp is not proof of a new sample.
            // If no timestamp is supplied, a successful live response may renew freshness.
            let marker = liveBattery?.refreshTime?.trimmingCharacters(in: .whitespacesAndNewlines)
            let observationMarker = marker.flatMap { $0.isEmpty ? nil : $0 }
            if let activity = existing.first {
                let heartbeat = Date().timeIntervalSince(lastPushAt) >= 45
                    && (observationMarker == nil || observationMarker != lastObservationMarker)
                guard pushKey != lastPushKey || heartbeat else { return }
                lastPushKey = pushKey
                lastPushAt = Date()
                lastObservationMarker = observationMarker
                Task { await activity.update(content) }
            } else {
                lastPushKey = pushKey
                lastPushAt = Date()
                lastObservationMarker = observationMarker
                let attributes = ChargeActivityAttributes(vin: vin)
                _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
            }
        } else {
            endAll()
        }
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
