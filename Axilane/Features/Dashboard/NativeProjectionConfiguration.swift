#if canImport(NinebotDashCore)
import Foundation
import NinebotDashCore

/// Validated configuration for the original upstream NinebotStreamer.
/// A valid configuration does not grant permission to start a session.
struct NativeProjectionConfiguration: Equatable {
    enum ValidationError: Error { case invalidAddress, invalidFrameRate }
    let model: NinebotDashboardModel
    let targetIP: String
    let requestedFPS: Int
    let effectiveFPS: Int

    static func defaultFPS(for model: NinebotDashboardModel) -> Int {
        model.availableFpsOptions.min {
            abs($0 - model.recommendedFps) < abs($1 - model.recommendedFps)
        } ?? 15
    }

    init(model: NinebotDashboardModel, address: String, fps: Int) throws {
        let ip = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = ip.isEmpty && model.brand != .zeeho ? model.defaultIP : ip
        if !resolved.isEmpty {
            let parts = resolved.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 4,
                parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) }
                    && $0.count <= 3 && ($0.count == 1 || $0.first != "0")
                    && Int($0).map { (0...255).contains($0) } == true }),
                let first = Int(parts[0]), first > 0, first != 127, first < 224,
                resolved != "255.255.255.255"
            else { throw ValidationError.invalidAddress }
        }
        let selected = fps == 0 ? Self.defaultFPS(for: model) : fps
        guard model.availableFpsOptions.contains(selected) else { throw ValidationError.invalidFrameRate }
        self.model = model
        targetIP = resolved
        requestedFPS = selected
        effectiveFPS = max(8, min(model.maxFps, selected))
    }

    var addressLabel: String {
        targetIP.isEmpty ? "自动查找（默认 \(model.defaultIP)）" : targetIP
    }
}
#endif
