import Foundation

/// Shared session contract for future CarPlay and native dashboard transport integration.
/// A stale release can never unlock a newer session. No implicit preemption.
final class ProjectionSessionGate {
    enum Owner: String { case carPlay, nativeDashboard, controllerDiagnostic }
    struct Lease: Equatable {
        let owner: Owner
        fileprivate let id: UUID
    }

    static let shared = ProjectionSessionGate()
    private let lock = NSLock()
    private var active: Lease?

    func acquire(_ owner: Owner) -> Lease? {
        lock.lock()
        defer { lock.unlock() }
        guard active == nil else { return nil }
        let lease = Lease(owner: owner, id: UUID())
        active = lease
        return lease
    }

    @discardableResult
    func release(_ lease: Lease) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard active == lease else { return false }
        active = nil
        return true
    }

    var owner: Owner? {
        lock.lock()
        defer { lock.unlock() }
        return active?.owner
    }
}
