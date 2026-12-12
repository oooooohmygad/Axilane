#if canImport(NinebotDashCore) && POLARIS_NATIVE_TRANSPORT
import Foundation
import CoreVideo
import NinebotDashCore

/// Protocol-reported dimensions are runtime data, never new catalog models.
enum NativeProjectionProfile {
    static func resolve(model: NinebotDashboardModel, negotiated: ZeehoFrameSize?) -> DashScreenProfile? {
        let base = model.screenProfile
        guard model.brand == .zeeho else { return base }
        guard let size = negotiated,
              ZeehoFrameSize.negotiateSixTwoInch(reported: size) == size else { return nil }
        if size.width == model.width && size.height == model.height { return base }
        // Both registered ZEEHO profiles have no keepouts. Keep brand and screen identity.
        guard base.topInset == 0, base.bottomInset == 0, base.leftInset == 0,
              base.rightInset == 0, base.floatingKeepout == nil, base.extraKeepouts.isEmpty else { return nil }
        return DashScreenProfile(id: base.id, displayName: base.displayName,
            width: Double(size.width), height: Double(size.height),
            physicalInches: base.physicalInches, brand: base.brand, screenSize: base.screenSize)
    }
}

/// Single-use upstream streamer per session. Start/submit/stop are serialized by the main actor.
/// No automatic connection, BLE authentication, or release build activation.
/// The integration caller must explicitly authorize a stationary bench test.
@MainActor
final class NativeProjectionTransport {
    enum State: Equatable { case idle, active, stopping }
    private enum Engine {
        case ninebot(NinebotStreamer)
        case zeeho(ZeehoPXCStreamer)
    }
    private var engine: Engine?
    private var lease: ProjectionSessionGate.Lease?
    private var config: NativeProjectionConfiguration?
    private var theme: DashboardTheme?
    private var renderer: NativeProjectionFrameRenderer?
    private var mode: NativeProjectionDataMode = .simulated
    private var rendering = false
    private let gate: ProjectionSessionGate
    private(set) var state: State = .idle

    init(gate: ProjectionSessionGate = .shared) { self.gate = gate }

    var acceptsFrames: Bool {
        guard state == .active else { return false }
        switch engine {
        case .ninebot(let value): return value.acceptsVideoFrames
        case .zeeho(let value): return value.acceptsVideoFrames && value.polarisNegotiatedSize != nil
        case nil: return false
        }
    }

    var negotiatedSizeText: String? {
        guard state == .active, let config else { return nil }
        switch engine {
        case .ninebot: return config.model.resolutionText
        case .zeeho(let value): return value.polarisNegotiatedSize?.description
        case nil: return nil
        }
    }

    var stats: NinebotStreamStats? {
        switch engine {
        case .ninebot(let value): return value.stats
        case .zeeho(let value): return value.stats
        case nil: return nil
        }
    }

    @discardableResult
    func startBench(configuration: NativeProjectionConfiguration, theme: DashboardTheme,
                    confirmedStationaryBench: Bool, powerSaving: Bool = true,
                    mode: NativeProjectionDataMode = .simulated) -> Bool {
        guard confirmedStationaryBench, state == .idle,
              NativeThemeSelection.canRender(theme, model: configuration.model),
              let token = gate.acquire(.nativeDashboard) else { return false }
        lease = token
        config = configuration
        self.theme = theme
        self.mode = mode
        renderer = NativeProjectionFrameRenderer()
        state = .active
        if configuration.model.brand == .zeeho {
            let value = ZeehoPXCStreamer()
            engine = .zeeho(value)
            value.start(targetIP: configuration.targetIP, model: configuration.model,
                        fps: configuration.effectiveFPS)
        } else {
            let value = NinebotStreamer()
            engine = .ninebot(value)
            value.setPowerSavingEnabled(powerSaving)
            value.start(targetIP: configuration.targetIP, model: configuration.model,
                        fps: configuration.effectiveFPS)
        }
        return true
    }

    /// Explicit stationary test snapshots only. Mode and freshness are checked before and after render.
    /// No frame is submitted when the upstream has no video demand or PXC dimensions.
    @discardableResult
    func submitBench(_ snapshot: TelemetrySnapshot, deadline: Date? = nil) async -> Bool {
        guard state == .active, !rendering, let token = lease, let engine, let config,
              let theme, let renderer,
              NativeProjectionFramePolicy.accepts(snapshot, mode: mode, deadline: deadline) else { return false }
        rendering = true
        defer { if lease == token { rendering = false } }
        let profile: DashScreenProfile?
        switch engine {
        case .ninebot(let value):
            guard value.acceptsVideoFrames else { return false }
            profile = NativeProjectionProfile.resolve(model: config.model, negotiated: nil)
        case .zeeho(let value):
            guard value.acceptsVideoFrames else { return false }
            profile = NativeProjectionProfile.resolve(model: config.model, negotiated: value.polarisNegotiatedSize)
        }
        guard let profile, profile.isCoveredBy(theme.compatibility),
              let frame = await renderer.render(snapshot: snapshot, theme: theme, profile: profile),
              !Task.isCancelled, state == .active, lease == token,
              NativeProjectionFramePolicy.accepts(snapshot, mode: mode, deadline: deadline) else { return false }
        switch engine {
        case .ninebot(let value):
            guard value.acceptsVideoFrames else { return false }
            value.submitFrame(frame)
        case .zeeho(let value):
            // Reject a frame if a reconnect changed the negotiated size while rendering.
            guard let size = value.polarisNegotiatedSize,
                  size.width == Int(profile.width), size.height == Int(profile.height),
                  value.acceptsVideoFrames else { return false }
            value.submitFrame(frame)
        }
        return true
    }

    func stop() {
        guard state == .active, let engine, let token = lease else { return }
        state = .stopping
        let completion: () -> Void = { [self] in
            Task { @MainActor in
                guard state == .stopping, lease == token else { return }
                self.engine = nil
                renderer = nil
                rendering = false
                config = nil
                theme = nil
                lease = nil
                gate.release(token)
                state = .idle
            }
        }
        switch engine {
        case .ninebot(let value): value.polarisStopAndDrain(completion: completion)
        case .zeeho(let value): value.polarisStopAndDrain(completion: completion)
        }
    }
}
#endif
