import Foundation

/// Cross-runtime peripheral reservation. Keep the original protocol-specific
/// central/delegate implementations; prevent both from claiming the same UUID.
/// A reservation survives cancellation until the owning central's terminal callback.
final class InstrumentPeripheralOwnership {
    static let shared = InstrumentPeripheralOwnership()
    private let lock = NSLock()
    private var owners: [UUID: UUID] = [:]
    static let hostOwner = UUID()

    func acquire(_ peripheral: UUID, owner: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard owners[peripheral] == nil else { return false }
        owners[peripheral] = owner
        return true
    }

    func release(_ peripheral: UUID, owner: UUID) {
        lock.lock(); defer { lock.unlock() }
        if owners[peripheral] == owner { owners.removeValue(forKey: peripheral) }
    }

    func releaseAll(owner: UUID) {
        lock.lock(); defer { lock.unlock() }
        owners = owners.filter { $0.value != owner }
    }
}
