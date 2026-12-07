#if canImport(NinebotDashCore)
import Foundation
import NinebotDashCore

struct DashboardNavigationFix: Sendable {
    let point: NavigationGeoPoint
    let reading: DashboardGPSReading
    let course: Double?

    func valid(at now: Date) -> Bool {
        reading.speed(at: now) != nil && reading.horizontalAccuracy <= 35 &&
        point.latitude.isFinite && abs(point.latitude) <= 90 &&
        point.longitude.isFinite && abs(point.longitude) <= 180
    }
}

/// One matcher per preview session. No HTTP, persistent coordinates, or implicit rerouting.
final class DashboardNavigationHUD {
    enum Result {
        case waiting
        case rerouteRequired
        case ready(NavigationHUDState)
    }
    private let engine = CyclingNavigationEngine()
    private var needsReplan = false
    private var lastFix: Date?
    private var latest: NavigationHUDState?
    init(route: NavigationRoute, uptime: Double) {
        engine.startRoute(route, at: uptime)
    }

    func update(fix: DashboardNavigationFix?, now: Date, uptime: Double) -> Result {
        if needsReplan { return .rerouteRequired }
        guard let fix, fix.valid(at: now), let speed = fix.reading.speed(at: now),
              uptime.isFinite, uptime >= 0 else { latest = nil; return .waiting }
        if let lastFix, fix.reading.observedAt <= lastFix {
            if fix.reading.observedAt == lastFix, let latest { return .ready(latest) }
            return .waiting
        }
        lastFix = fix.reading.observedAt
        let age = now.timeIntervalSince(fix.reading.observedAt)
        guard uptime >= age else { return .waiting }
        // Course may be invalid when stationary. Do not invent a moving heading.
        let heading = fix.course.flatMap { $0.isFinite && (0..<360).contains($0) ? $0 : nil }
        guard speed < 4 || heading != nil else { latest = nil; return .waiting }
        let out = engine.update(wgs84Point: fix.point, gpsAccuracyMeters: fix.reading.horizontalAccuracy,
            headingDegrees: heading ?? 0, speedKmh: speed, uptime: uptime,
            fixUptime: uptime - age, simpleMode: true)
        if out.shouldRequestReroute || out.hudState.status == .rerouting ||
            !out.hudState.offRouteMeters.isFinite || out.hudState.offRouteMeters > 50 {
            needsReplan = true
            latest = nil
            return .rerouteRequired
        }
        guard out.hudState.status == .navigating || out.hudState.status == .arrived else {
            latest = nil; return .waiting
        }
        latest = out.hudState
        return .ready(out.hudState)
    }
}
#endif
