#if canImport(NinebotDashCore)
import SwiftUI
import NinebotDashCore

/// Explicit route handoff from the existing planning sheet to phone preview.
/// Retained only in memory, cleared on background or explicit end.
@MainActor
final class DashboardSelectedRoute: ObservableObject {
    static let shared = DashboardSelectedRoute()
    @Published private(set) var route: NavigationRoute?
    @Published private(set) var revision = UUID()
    func select(_ route: NavigationRoute) {
        guard DashboardNavigationPolicy.acceptable(route, mode: route.travelMode) else { return }
        self.route = route
        revision = UUID()
    }
    func clear() {
        guard route != nil else { return }
        route = nil
        revision = UUID()
    }
}
#endif
