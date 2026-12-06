#if canImport(NinebotDashCore)
import Foundation
import NinebotDashCore

/// An offline-testable read-only protocol boundary. No CBCentralManager, scan,
/// connect, device writes, parameter writes, or auto-connect in this layer.
/// A future single-owner BLE transport must check permits() at dispatch too.
enum DashboardSuniuReadPolicy {
    private static let allowed: Set<Data> = [
        SuniuBLEConstants.cmdConnect, SuniuBLEConstants.cmdFaults,
        SuniuBLEConstants.cmdFuncGear, SuniuBLEConstants.cmdRunRealtime
    ]
    static func permits(_ data: Data) -> Bool { allowed.contains(data) }
    static func checked(_ frames: [ControllerOutboundFrame]) -> [ControllerOutboundFrame]? {
        guard frames.allSatisfy({ permits($0.data) }) else { return nil }
        return frames
    }
}

struct DashboardControllerReading: Equatable {
    let observedAt: Date
    let voltage: Double
    let current: Double
    let power: Double
    let rpm: Int
    func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(observedAt)
        return age >= 0 && age <= 3
    }
}

/// One serial owner per future explicitly selected controller connection.
/// Uses pinned upstream parser and polling planner, not reimplemented framing.
final class DashboardSuniuReadSession {
    private let driver = SuniuControllerDriver()
    private let config = ExternalControllerConfig(enabled: true, kind: .suniu,
        useControllerSpeed: false, autoConnectOnStream: false, autoSyncParamsOnConnect: false)
    private var telemetry = ExternalControllerTelemetry()
    private var reading: DashboardControllerReading?
    private var started: TimeInterval?
    private var lastRealtime: TimeInterval?
    private var lastWrite: TimeInterval?

    func start(at uptime: TimeInterval) -> [ControllerOutboundFrame]? {
        stop()
        guard uptime.isFinite, uptime > 0,
              let frames = DashboardSuniuReadPolicy.checked(driver.initialReadOnlyFrames(config: config)) else { return nil }
        started = uptime
        return frames
    }

    func stop() {
        driver.reset()
        telemetry = ExternalControllerTelemetry()
        reading = nil
        started = nil
        lastRealtime = nil
        lastWrite = nil
    }

    func next(at uptime: TimeInterval) -> [ControllerOutboundFrame]? {
        guard let started, uptime.isFinite, uptime >= started else { return nil }
        let frames = driver.nextReadOnlyFrames(uptime: uptime, connectedAtUptime: started,
            lastValidFrameUptime: lastRealtime, lastWriteUptime: lastWrite,
            currentTelemetry: telemetry, config: config).frames
        guard let checked = DashboardSuniuReadPolicy.checked(frames) else { stop(); return nil }
        return checked
    }

    func noteDispatched(_ data: Data, uptime: TimeInterval) -> Bool {
        guard let started, uptime.isFinite, uptime >= started,
              DashboardSuniuReadPolicy.permits(data) else { stop(); return false }
        lastWrite = uptime
        return true
    }

    func ingest(_ data: Data, now: Date, uptime: TimeInterval) {
        guard let started, uptime.isFinite, uptime >= started,
              lastRealtime.map({ uptime >= $0 }) ?? true else { return }
        let result = driver.ingestNotification(data, into: &telemetry, config: config, now: now, uptime: uptime)
        guard result.telemetryUpdated, result.speedUpdated,
              telemetry.lastUpdatedAt == now, telemetry.lastSpeedUpdatedUptime == uptime,
              let v = telemetry.packVoltageVolts, (10...320).contains(v),
              let i = telemetry.lineCurrentAmps, i.isFinite, abs(i) <= 1500,
              let p = telemetry.powerWatts, p.isFinite, abs(p - v * i) <= 0.01,
              let rpm = telemetry.rawRpm, abs(rpm) <= 15000 else { return }
        lastRealtime = uptime
        reading = DashboardControllerReading(observedAt: now, voltage: v, current: i, power: p, rpm: rpm)
    }

    func current(now: Date, uptime: TimeInterval) -> DashboardControllerReading? {
        guard let reading, reading.isFresh(at: now), let lastRealtime,
              uptime.isFinite, uptime >= lastRealtime, uptime - lastRealtime <= 3 else { return nil }
        return reading
    }
}
#endif
