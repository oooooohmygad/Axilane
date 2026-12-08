import Foundation

/// Local Golden lithium discovery and captured GATT identity.
/// Keep UUID matching independent of the host brand enumeration.
enum AxilaneHuangjinDiscovery {
    static let service = "FF04"
    static let notify = "FF01"
    static let write = "FF02"
    static let auxiliaryService = "00400001-B5A3-F393-E0A9-E50E24DCCA9E"
    static let auxiliaryNotify = "00400003-B5A3-F393-E0A9-E50E24DCCA9E"

    static func matchesName(_ name: String) -> Bool {
        let upper = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return ["03HJ", "HJEB", "黄金锂电"].contains { upper.hasPrefix($0) }
    }

    static func matchesService(_ uuid: String) -> Bool {
        let upper = uuid.uppercased()
        return upper == service || upper == "0000FF04-0000-1000-8000-00805F9B34FB"
    }

    static func isCompatibleNotifyError(_ error: Error?) -> Bool {
        let att = error as NSError?
        return att?.domain == "CBATTErrorDomain" && att?.code == 10
    }
}
