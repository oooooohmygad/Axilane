#if canImport(NinebotDashCore)
import Foundation
import NinebotDashCore

enum DashboardSpeedResponse: Double, CaseIterable {
    case light = 0.8, standard = 1.4, aggressive = 2.0
    var label: String {
        switch self { case .light: return "轻度"; case .standard: return "标准"; case .aggressive: return "激进" }
    }
}

/// Single serial owner; reset at every session. Never extrapolate without a fresh GPS anchor.
final class NativeSpeedFusion {
    struct Estimate {
        let speedKmh: Double
        let forwardG: Double
    }
    private let engine = SpeedFusionEngine()
    private var anchor: DashboardGPSReading?
    private var lastMotion: TimeInterval?
    private var enabled = false

    func reset(enabled: Bool, response: DashboardSpeedResponse) {
        engine.reset()
        engine.fusionEnabled = enabled
        engine.gpsInternalLagSeconds = response.rawValue
        self.enabled = enabled
        anchor = nil
        lastMotion = nil
    }

    func ingestGPS(_ reading: DashboardGPSReading, now: Date, uptime: TimeInterval,
                   course: Double? = nil, courseAccuracy: Double = -1) {
        guard reading.speed(at: now) != nil, uptime.isFinite, uptime > 0,
              anchor.map({ reading.observedAt > $0.observedAt }) ?? true else { return }
        if let anchor, reading.observedAt.timeIntervalSince(anchor.observedAt) > 3 {
            engine.reset()
            lastMotion = nil
        }
        anchor = reading
        engine.ingestGPSSpeed(gpsSpeedMps: reading.speedMetersPerSecond,
            speedAccuracyMps: reading.speedAccuracy, fixAgeSeconds: now.timeIntervalSince(reading.observedAt),
            uptime: uptime, courseDegrees: course, courseAccuracyDeg: courseAccuracy)
    }

    func ingestMotion(x: Double, y: Double, rotation: Double, uptime: TimeInterval) {
        guard enabled, anchor != nil, x.isFinite, y.isFinite, rotation.isFinite,
              rotation >= 0, uptime.isFinite, uptime > 0,
              lastMotion.map({ uptime > $0 }) ?? true else { return }
        lastMotion = uptime
        engine.ingestHorizontalWorldAccel(axMps2: x, ayMps2: y, rotationRateMag: rotation, uptime: uptime)
    }

    func estimate(now: Date, uptime: TimeInterval) -> Estimate? {
        guard let raw = anchor?.speed(at: now) else { return nil }
        guard enabled, let lastMotion, uptime >= lastMotion, uptime - lastMotion <= 0.25,
              engine.speedKmh.isFinite, (0...360).contains(engine.speedKmh),
              engine.forwardG.isFinite else { return Estimate(speedKmh: raw, forwardG: 0) }
        return Estimate(speedKmh: engine.speedKmh, forwardG: engine.forwardG)
    }
}
#endif
