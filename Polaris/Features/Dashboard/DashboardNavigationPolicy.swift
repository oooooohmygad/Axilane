#if canImport(NinebotDashCore)
import Foundation
import NinebotDashCore

/// No stale or inaccurate origin, and never silently substitute a car route.
enum DashboardNavigationPolicy {
    static func origin(latitude: Double, longitude: Double, accuracy: Double,
                       observedAt: Date, now: Date) -> NavigationGeoPoint? {
        let age = now.timeIntervalSince(observedAt)
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180,
              accuracy.isFinite, (0...35).contains(accuracy), age >= 0, age <= 30 else { return nil }
        return GeoCoordMath.wgs84ToGcj02(.init(latitude: latitude, longitude: longitude))
    }

    static func acceptable(_ route: NavigationRoute, mode: NavigationTravelMode) -> Bool {
        route.travelMode == mode && !route.usedLongDistanceFallback &&
        route.totalDistanceMeters.isFinite && route.totalDistanceMeters > 0 &&
        route.totalDurationSeconds.isFinite && route.totalDurationSeconds > 0 &&
        !route.steps.isEmpty
    }
}
#endif
