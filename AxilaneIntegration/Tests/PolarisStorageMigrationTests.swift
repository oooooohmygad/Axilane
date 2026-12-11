import Foundation

@main
struct PolarisStorageMigrationTests {
    static func main() {
        let suiteName = "com.hanlin.polaris.migration.test.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("Could not create test UserDefaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Seed legacy static and dynamic per-VIN keys.
        defaults.set("zeeho6.2inch", forKey: "axilane.instrument.target")
        defaults.set(Data([1, 2, 3, 4]), forKey: "axilane.range.profile.VIN123456")
        defaults.set(true, forKey: "axilane.preview.imuFusion")
        defaults.set("existing-new-value", forKey: "polaris.preview.theme")
        defaults.set("old-theme-value", forKey: "axilane.preview.theme")

        let count = PolarisStorageMigration.migrateIfNeeded(defaults: defaults)
        precondition(count == 3, "Expected 3 migrated keys, got \(count)")
        precondition(defaults.string(forKey: "polaris.instrument.target") == "zeeho6.2inch")
        precondition(defaults.data(forKey: "polaris.range.profile.VIN123456") == Data([1, 2, 3, 4]))
        precondition(defaults.bool(forKey: "polaris.preview.imuFusion") == true)
        // Must never clobber an already-written polaris.* key.
        precondition(defaults.string(forKey: "polaris.preview.theme") == "existing-new-value")
        // Must preserve legacy keys non-destructively.
        precondition(defaults.string(forKey: "axilane.instrument.target") == "zeeho6.2inch")
        // Second call must be idempotent no-op.
        precondition(PolarisStorageMigration.migrateIfNeeded(defaults: defaults) == 0)

        print("POLARIS storage key migration contracts passed")
    }
}
