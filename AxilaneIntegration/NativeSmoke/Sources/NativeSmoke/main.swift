import CoreVideo
import Foundation
import NinebotDashCore

let themes: [DashboardTheme] = [.cyberSport, .daylightClean, .trackPro]
let models = NinebotDashboardModel.allCases
var profiles = models.map { $0.screenProfile }
precondition(models.count == 5, "Review changed upstream model registry")
for model in models {
    precondition(Int(model.screenProfile.width) == model.width)
    precondition(Int(model.screenProfile.height) == model.height)
}
for (width, height) in [(1024,484), (2048,968)] {
    let reported = ZeehoFrameSize(width: width, height: height)
    guard let negotiated = ZeehoFrameSize.negotiateSixTwoInch(reported: reported) else {
        fatalError("Expected PXC resolution was rejected")
    }
    precondition(negotiated.width == width && negotiated.height == height)
    let standard = DashScreenProfile.zeehoSixTwoInch
    profiles.append(DashScreenProfile(id: standard.id, displayName: "PXC evaluation",
                                      width: Double(width), height: Double(height),
                                      physicalInches: standard.physicalInches,
                                      brand: standard.brand, screenSize: standard.screenSize))
}
let simulator = DemoRideSimulator()
let snapshot = simulator.advance(dt: 0.1, dashboardConnected: false)
var count = 0
for profile in profiles {
    for theme in themes {
        precondition(profile.isCoveredBy(theme.compatibility))
        // Independent renderer per case; do not transfer cached state across themes.
        let renderer = DashboardRenderer()
        guard let frame = renderer.renderPixelBuffer(snapshot: snapshot, theme: theme, screenProfile: profile),
              CVPixelBufferGetWidth(frame) == Int(profile.width),
              CVPixelBufferGetHeight(frame) == Int(profile.height),
              renderer.makeCGImage(from: frame) != nil else {
            fatalError("Native renderer produced no valid frame: \(theme.rawValue) \(profile.width)x\(profile.height)")
        }
        count += 1
        print("PASS \(theme.rawValue) \(Int(profile.width))x\(Int(profile.height))")
    }
}
precondition(count == 21)
print("21 native rendering cases passed. No casting or IPA produced.")
