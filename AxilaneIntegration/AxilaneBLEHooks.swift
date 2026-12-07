// Axilane integration boundary. No replacement BLE protocol or client.
#if os(iOS)
import Foundation

public struct AxilaneBLEHooks: @unchecked Sendable {
    public let acquire: (UUID, UUID) -> Bool
    public let acquireBattery: (UUID, UUID) -> Bool
    public let release: (UUID, UUID) -> Void
    public let releaseAll: (UUID) -> Void
    public init(acquire: @escaping (UUID, UUID) -> Bool,
                acquireBattery: @escaping (UUID, UUID) -> Bool,
                release: @escaping (UUID, UUID) -> Void,
                releaseAll: @escaping (UUID) -> Void) {
        self.acquire = acquire
        self.acquireBattery = acquireBattery
        self.release = release
        self.releaseAll = releaseAll
    }
}
#endif
