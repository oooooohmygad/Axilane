// Axilane host boundary. No transport or vehicle protocol implementation.
#if os(iOS)
import Foundation

/// Called by the original MainActor controller, at its existing start/stop
/// boundaries. Each successful acquisition returns its own exact release action.
@MainActor
public struct AxilaneProjectionHooks {
    public let acquire: () -> (() -> Void)?
    public init(acquire: @escaping () -> (() -> Void)?) {
        self.acquire = acquire
    }
}
#endif
