import Foundation

/// One-time, non-destructive migration of legacy `axilane.*` UserDefaults keys to `polaris.*`.
/// Runs synchronously before views/stores read preferences so existing rider settings,
/// dashboard targets, trip totals and per-VIN range learning profiles never reset on upgrade.
enum PolarisStorageMigration {
    static let legacyPrefix = "axilane."
    static let currentPrefix = "polaris."
    static let sentinelKey = "polaris.storage.migratedFromAxilane.v1"

    @discardableResult
    static func migrateIfNeeded(defaults: UserDefaults = .standard) -> Int {
        guard !defaults.bool(forKey: sentinelKey) else { return 0 }
        let snapshot = defaults.dictionaryRepresentation()
        var migratedCount = 0
        for (key, value) in snapshot where key.hasPrefix(legacyPrefix) {
            let suffix = key.dropFirst(legacyPrefix.count)
            let newKey = currentPrefix + suffix
            if defaults.object(forKey: newKey) == nil {
                defaults.set(value, forKey: newKey)
                migratedCount += 1
            }
        }
        defaults.set(true, forKey: sentinelKey)
        return migratedCount
    }
}
