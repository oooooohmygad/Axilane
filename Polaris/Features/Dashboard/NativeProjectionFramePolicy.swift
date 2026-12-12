#if canImport(NinebotDashCore) && POLARIS_NATIVE_TRANSPORT
import Foundation
import CoreVideo
import NinebotDashCore

enum NativeProjectionDataMode: String, CaseIterable {
    case simulated = "模拟骑行"
    case liveGPS = "真实 GPS / 电池"
}

/// Private stationary evaluation only. GPS is not a safety interlock or certified speed sensor.
enum NativeProjectionFramePolicy {
    static func accepts(_ snapshot: TelemetrySnapshot, mode: NativeProjectionDataMode,
                        deadline: Date?, now: Date = Date()) -> Bool {
        switch mode {
        case .simulated:
            return snapshot.isSimulated
        case .liveGPS:
            guard let deadline, now <= deadline, !snapshot.isSimulated, snapshot.hasGPSFix,
                  snapshot.speedKmh.isFinite, (0...5).contains(snapshot.speedKmh) else { return false }
            let age = now.timeIntervalSince(snapshot.timestamp)
            return age >= 0 && age <= 3
        }
    }
}

/// Each transport session gets its own serial rendering actor.
/// No rendering or simulated fallback happens on the UI actor.
actor NativeProjectionFrameRenderer {
    private let renderer = DashboardRenderer()

    func render(snapshot: TelemetrySnapshot, theme: DashboardTheme,
                profile: DashScreenProfile) -> CVPixelBuffer? {
        guard !Task.isCancelled, profile.isCoveredBy(theme.compatibility),
              let frame = renderer.renderPixelBuffer(snapshot: snapshot, theme: theme, screenProfile: profile),
              CVPixelBufferGetWidth(frame) == Int(profile.width),
              CVPixelBufferGetHeight(frame) == Int(profile.height) else { return nil }
        return frame
    }
}
#endif
