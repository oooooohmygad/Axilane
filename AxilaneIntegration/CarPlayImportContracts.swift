import Foundation

@main
struct CarPlayImportContracts {
    static func main() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        func expect(_ condition: Bool, _ label: String) {
            precondition(condition, label)
        }
        let empty = try CPAccessoryIdentity.readStagedIdentity(at: dir)
        expect(empty == nil, "empty directory")
        let chain = dir.appendingPathComponent("certificate.p7b")
        let leaf = dir.appendingPathComponent("leaf.cer")
        let key = dir.appendingPathComponent("private.x963")
        // Deliberately invalid synthetic input; no real credentials.
        try Data([1]).write(to: chain)
        do {
            _ = try CPAccessoryIdentity.readStagedIdentity(at: dir)
            fatalError("partial staging accepted")
        } catch {
            expect(error.localizedDescription.contains("leaf.cer"), "missing filename reported")
        }
        expect(fm.fileExists(atPath: chain.path), "partial import retained")
        try Data([2]).write(to: leaf)
        try Data().write(to: key)
        do {
            _ = try CPAccessoryIdentity.readStagedIdentity(at: dir)
            fatalError("empty file accepted")
        } catch {
            expect(error.localizedDescription.contains("private.x963"), "empty filename reported")
        }
        try Data([3]).write(to: key)
        guard let (c, l, k) = try CPAccessoryIdentity.readStagedIdentity(at: dir) else { fatalError("staging not read") }
        do {
            _ = try CPAccessoryIdentity(certificateChain: c, leafCertificate: l, privateKeyX963: k)
            fatalError("invalid synthetic input accepted")
        } catch {
            expect([chain, leaf, key].allSatisfy { fm.fileExists(atPath: $0.path) }, "invalid files retained")
        }
        print("CarPlay local staging contracts passed (synthetic data; no MFi credentials or Keychain access).")
    }
}
