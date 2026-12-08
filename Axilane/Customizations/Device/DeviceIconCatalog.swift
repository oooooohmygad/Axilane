/// Axilane-owned SF Symbol identities; no SwiftUI, BLE or classification logic.
enum AxilaneDeviceIconCatalog {
    static let battery = "battery.100.bolt"
    static let controller = "memorychip"
    static let meterGroup = "gauge"

    static func symbol(for kind: DeviceKind) -> String {
        switch kind {
        case .bms: return battery
        case .shilanLight: return "headlight.low.beam"
        case .charger: return "powerplug"
        case .dianjingMeter: return "speedometer"
        case .lamp: return "headlight.daytime"
        case .dashcam: return "videocam"
        case .meterZX, .meterBlueBabe, .meterDL: return "gauge.with.dots.needle.50percent"
        }
    }
}
