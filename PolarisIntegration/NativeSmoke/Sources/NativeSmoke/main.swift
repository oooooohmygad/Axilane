import CoreVideo
import Foundation
import NinebotDashCore

let themes: [DashboardTheme] = [.cyberSport, .daylightClean, .trackPro]
let models = NinebotDashboardModel.allCases
let profiles = models.map { $0.screenProfile }
let expected: [String: String] = [
    "4.3inch": "480x272",
    "5inch": "848x480",
    "7inch": "1024x600",
    "zeeho6.2inch": "1024x480",
    "zeehoae3": "1600x770"
]
precondition(models.count == expected.count, "Review changed upstream model registry")
precondition(Set(models.map { $0.rawValue }) == Set(expected.keys))
for model in models {
    precondition(expected[model.rawValue] == "\(model.width)x\(model.height)")
}
let standard = ZeehoFrameSize(width: 1024, height: 480)
precondition(ZeehoFrameSize.negotiateSixTwoInch(reported: standard) == standard)
for model in models {
    precondition(Int(model.screenProfile.width) == model.width)
    precondition(Int(model.screenProfile.height) == model.height)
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
precondition(count == 15)
print("15 native rendering cases passed. No casting or IPA produced.")

let all = DashboardTheme.allCases
precondition(Set(all).count == all.count)
precondition(NativeThemeSelection.filtered(category: .all, style: nil, favorites: []).count == all.count)
let favoriteSet: Set<DashboardTheme> = [.cyberSport, .asuka]
let encoded = ThemeFavorites.encode(favoriteSet)
precondition(ThemeFavorites.decode(encoded) == favoriteSet)
precondition(Set(NativeThemeSelection.filtered(category: .favorites, style: nil, favorites: favoriteSet)) == favoriteSet)
precondition(NativeThemeSelection.filtered(category: .all, style: nil, favorites: favoriteSet).prefix(2).allSatisfy { favoriteSet.contains($0) })
precondition(NativeThemeSelection.filtered(category: .official, style: nil, favorites: []).allSatisfy { $0.tier == .official })
precondition(NativeThemeSelection.filtered(category: .community, style: nil, favorites: []).allSatisfy { $0.tier == .community })
for tag in ThemeStyleTag.allCases {
    let actual = NativeThemeSelection.filtered(category: .all, style: tag, favorites: [])
    precondition(Set(actual) == Set(all.filter { $0.styleTags.contains(tag) }))
}
for model in models {
    precondition(!NativeThemeSelection.canRender(.asuka, model: model))
    precondition(NativeThemeSelection.resolved(.asuka, model: model) != .asuka)
    for theme in themes {
        precondition(NativeThemeSelection.canRender(theme, model: model))
        precondition(NativeThemeSelection.resolved(theme, model: model) == theme)
    }
}
print("Registry, favorites, category/style filters and preview allowlist passed: \(all.count) registered themes.")

let sampleTime = Date(timeIntervalSince1970: 1000)
func gpsSample(age: Double = 0, speed: Double = 10, accuracy: Double = 12, speedAccuracy: Double = 1) -> DashboardGPSReading {
    DashboardGPSReading(observedAt: sampleTime.addingTimeInterval(-age),
                        speedMetersPerSecond: speed, horizontalAccuracy: accuracy, speedAccuracy: speedAccuracy)
}
let batterySample = DashboardBatterySample.validated(source: .bms, observedAt: sampleTime,
    soc: 84, voltage: 79.4, current: -12, power: -952.8)
guard let live = NativeLiveSnapshot.make(gps: gpsSample(), battery: batterySample, now: sampleTime) else {
    fatalError("Valid GPS snapshot rejected")
}
precondition(live.speedKmh == 36 && live.hasGPSFix && !live.isSimulated)
precondition(live.vehicleBatteryPercent == 84 && live.vehicleBatteryVoltage == 79.4)
precondition(live.batterySourceKind == .smartBMS && !live.batteryIsEstimated)
precondition(live.vehiclePowerWatts == nil && !live.dashboardConnected)
precondition(NativeLiveSnapshot.make(gps: nil, battery: batterySample, now: sampleTime) == nil)
for invalid in [gpsSample(age: 4), gpsSample(age: -1), gpsSample(speed: -1),
                gpsSample(speed: .nan), gpsSample(accuracy: 51), gpsSample(speedAccuracy: -1),
                gpsSample(speedAccuracy: 4)] {
    precondition(NativeLiveSnapshot.make(gps: invalid, battery: batterySample, now: sampleTime) == nil)
}
precondition(NativeLiveSnapshot.make(gps: gpsSample(speed: 0), battery: nil, now: sampleTime)?.speedKmh == 0)
let expired = DashboardBatterySample.validated(source: .zx, observedAt: sampleTime.addingTimeInterval(-9),
    soc: 90, voltage: 80, current: nil, power: nil)
guard let noBattery = NativeLiveSnapshot.make(gps: gpsSample(), battery: expired, now: sampleTime) else {
    fatalError("Missing battery must not block valid GPS")
}
precondition(noBattery.vehicleBatteryPercent == nil && noBattery.vehicleBatteryVoltage == nil)
precondition(noBattery.batterySourceKind == .none)
let meter = DashboardBatterySample.validated(source: .dl, observedAt: sampleTime,
    soc: 0, voltage: 70, current: nil, power: nil)
let zeroSOC = NativeLiveSnapshot.make(gps: gpsSample(), battery: meter, now: sampleTime)
precondition(zeroSOC?.vehicleBatteryPercent == 0 && zeroSOC?.batterySourceKind == .vehicleBLE)
print("Live snapshot validation passed: invalid/expired GPS rejected; missing battery stays nil.")

let thumbnails = NativeThumbnailCache()
for model in models {
    for theme in themes {
        guard let image = await thumbnails.image(theme: theme, model: model, scale: 80) else {
            fatalError("Thumbnail render failed")
        }
        precondition(image.width == 360)
        let expectedHeight = Int((360.0 * Double(model.height) / Double(model.width)).rounded())
        precondition(image.height == expectedHeight)
    }
}
let first = await thumbnails.image(theme: .cyberSport, model: .fiveInch, scale: 80)
let again = await thumbnails.image(theme: .cyberSport, model: .fiveInch, scale: 80)
precondition(first != nil && first === again)
let forbidden = await thumbnails.image(theme: .asuka, model: .zeehoSixTwoInch, scale: 80)
precondition(forbidden == nil)
let invalidScale = await thumbnails.image(theme: .cyberSport, model: .fiveInch, scale: 0)
precondition(invalidScale == nil)
for model in models {
    for theme in themes {
        let next = await thumbnails.image(theme: theme, model: model, scale: 120)
        precondition(next != nil)
    }
}
let cacheCount = await thumbnails.count
precondition(cacheCount == 20)
print("Native thumbnail size, cache reuse, LRU capacity and allowlist tests passed.")

for model in models {
    let config = try NativeProjectionConfiguration(model: model, address: "", fps: 0)
    precondition(config.targetIP == (model.brand == .zeeho ? "" : model.defaultIP))
    precondition(model.availableFpsOptions.contains(config.requestedFPS))
    precondition(config.effectiveFPS <= model.maxFps)
    for fps in model.availableFpsOptions {
        let selected = try NativeProjectionConfiguration(model: model, address: "192.168.0.2", fps: fps)
        precondition(selected.effectiveFPS == max(8,min(model.maxFps,fps)))
    }
}
for address in ["example.com","192.168.0.256","1.2.3","127.0.0.1","224.1.1.1","192.168.00.1","0.0.0.0"] {
    do {
        _ = try NativeProjectionConfiguration(model: .fiveInch, address: address, fps: 15)
        fatalError("Invalid address accepted")
    } catch NativeProjectionConfiguration.ValidationError.invalidAddress {}
}
do {
    _ = try NativeProjectionConfiguration(model: .fiveInch, address: "", fps: 60)
    fatalError("Unsupported FPS accepted")
} catch NativeProjectionConfiguration.ValidationError.invalidFrameRate {}
print("Projection configuration: all five model profiles, automatic/default IP and FPS bounds passed.")

for model in models {
    let nominal = ZeehoFrameSize(width: model.width, height: model.height)
    let profile = NativeProjectionProfile.resolve(model: model, negotiated: model.brand == .zeeho ? nominal : nil)
    precondition(profile == model.screenProfile)
    if model.brand == .zeeho {
        precondition(NativeProjectionProfile.resolve(model: model, negotiated: nil) == nil)
        precondition(NativeProjectionProfile.resolve(model: model, negotiated: ZeehoFrameSize(width: 0, height: 0)) == nil)
    }
}
// Pure runtime size adaptation test; not a new instrument model or a hardware claim.
let runtime = ZeehoFrameSize(width: 1200, height: 600)
let resized = NativeProjectionProfile.resolve(model: .zeehoSixTwoInch, negotiated: runtime)
precondition(resized?.width == 1200 && resized?.height == 600)
precondition(resized?.brand == .zeeho && resized?.id == DashScreenProfile.zeehoSixTwoInch.id)
precondition(NinebotDashboardModel.allCases.count == 5)
let benchGate = ProjectionSessionGate()
let bench = await MainActor.run { NativeProjectionTransport(gate: benchGate) }
let benchConfig = try NativeProjectionConfiguration(model: .fiveInch, address: "", fps: 15)
let refused = await bench.startBench(configuration: benchConfig, theme: .cyberSport, confirmedStationaryBench: false)
precondition(!refused && benchGate.owner == nil)
let owner = benchGate.acquire(.carPlay)!
let occupied = await bench.startBench(configuration: benchConfig, theme: .cyberSport, confirmedStationaryBench: true)
precondition(!occupied && benchGate.owner == .carPlay)
precondition(benchGate.release(owner))
let idleUDP = NinebotStreamer()
await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
    idleUDP.polarisStopAndDrain { continuation.resume() }
}
let idlePXC = ZeehoPXCStreamer()
await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
    idlePXC.polarisStopAndDrain { continuation.resume() }
}
precondition(!idleUDP.stats.isRunning && !idlePXC.stats.isRunning)
precondition(idlePXC.polarisNegotiatedSize == nil)
print("Transport overlay, profile and denied-start/idle-drain tests passed. No network session started.")

let stationary = NativeLiveSnapshot.make(gps: gpsSample(speed: 0), battery: batterySample, now: sampleTime)!
let deadline = sampleTime.addingTimeInterval(3)
precondition(NativeProjectionFramePolicy.accepts(stationary, mode: .liveGPS, deadline: deadline, now: sampleTime))
precondition(!NativeProjectionFramePolicy.accepts(stationary, mode: .simulated, deadline: nil, now: sampleTime))
precondition(!NativeProjectionFramePolicy.accepts(snapshot, mode: .liveGPS, deadline: deadline, now: sampleTime))
precondition(!NativeProjectionFramePolicy.accepts(live, mode: .liveGPS, deadline: deadline, now: sampleTime))
precondition(!NativeProjectionFramePolicy.accepts(stationary, mode: .liveGPS, deadline: deadline, now: sampleTime.addingTimeInterval(4)))
precondition(!NativeProjectionFramePolicy.accepts(stationary, mode: .liveGPS, deadline: nil, now: sampleTime))
precondition(NativeProjectionFramePolicy.accepts(snapshot, mode: .simulated, deadline: nil))
let worker = NativeProjectionFrameRenderer()
for model in models {
    let frame = await worker.render(snapshot: stationary, theme: .cyberSport, profile: model.screenProfile)
    precondition(frame != nil)
    if let frame { precondition(CVPixelBufferGetWidth(frame) == model.width && CVPixelBufferGetHeight(frame) == model.height) }
}
print("Stationary live data policy and serial native renderer fixtures passed.")

let fusion = NativeSpeedFusion()
for response in DashboardSpeedResponse.allCases {
    fusion.reset(enabled: true, response: response)
    precondition(fusion.estimate(now: sampleTime, uptime: 100) == nil)
    fusion.ingestGPS(gpsSample(), now: sampleTime, uptime: 100)
    precondition(fusion.estimate(now: sampleTime, uptime: 100)?.speedKmh == 36)
    for i in 1...50 {
        fusion.ingestMotion(x: 0, y: 0, rotation: 0, uptime: 100 + Double(i)/50)
    }
    precondition(fusion.estimate(now: sampleTime.addingTimeInterval(1), uptime: 101) != nil)
    precondition(fusion.estimate(now: sampleTime.addingTimeInterval(4), uptime: 104) == nil)
    precondition(fusion.estimate(now: sampleTime.addingTimeInterval(2), uptime: 102)?.speedKmh == 36)
}
fusion.reset(enabled: false, response: .standard)
fusion.ingestGPS(gpsSample(), now: sampleTime, uptime: 100)
fusion.ingestMotion(x: 10, y: 0, rotation: 0, uptime: 100.02)
precondition(fusion.estimate(now: sampleTime, uptime: 100.02)?.speedKmh == 36)
precondition(NativeLiveSnapshot.make(gps: nil, battery: batterySample, now: sampleTime,
    estimate: .init(speedKmh: 10, forwardG: 0.1)) == nil)
print("Native speed fusion freshness, three response presets and GPS fallback passed.")

let nitro = NativeNitroPreview()
precondition(NitroColorPreset.allCases.count == 8)
for color in NitroColorPreset.allCases {
    let config = NitroBoostConfig(enabled: true, mode: .algorithmOnly, colorPreset: color, strobeDelaySec: 1.5)
    let rendered = nitro.apply(to: snapshot, config: config, dt: 0.2)
    precondition(rendered.nitro.colorId == color.rawValue && rendered.nitro.strobeDelaySec == 1.5)
    precondition(rendered.speedKmh == snapshot.speedKmh && rendered.isSimulated)
    let real = nitro.apply(to: stationary, config: config, dt: 0.2)
    precondition(!real.nitro.isActive && !real.nitro.isEnabled && !real.isSimulated)
}
let factory = nitro.apply(to: snapshot, config: NitroBoostConfig(enabled: true, mode: .factoryOnly), dt: 0.2)
precondition(!factory.nitro.isActive && !factory.nitro.hasTank)
let disabledNitro = nitro.apply(to: snapshot, config: .default, dt: 0.2)
precondition(!disabledNitro.nitro.isEnabled)
print("Nitro eight-color settings, factory absence and simulated-only isolation passed.")

var trip = DashboardTripAccumulator()
func tripFix(_ seconds: Double, _ speed: Double = 10) -> DashboardGPSReading {
    DashboardGPSReading(observedAt: sampleTime.addingTimeInterval(seconds), speedMetersPerSecond: speed,
                        horizontalAccuracy: 10, speedAccuracy: 1)
}
func tripNow(_ seconds: Double) -> Date { sampleTime.addingTimeInterval(seconds) }
trip.ingest(tripFix(0), now: tripNow(0))
trip.ingest(tripFix(2), now: tripNow(2))
precondition(abs(trip.statistics.distanceKm - 0.02) < 0.000001)
precondition(trip.statistics.movingSeconds == 2 && trip.statistics.maximumKmh == 36)
precondition(abs(trip.statistics.averageKmh - 36) < 0.000001)
let firstTrip = trip.statistics
trip.ingest(tripFix(2), now: tripNow(2)) // duplicate
trip.ingest(tripFix(1), now: tripNow(2)) // out of order
trip.ingest(tripFix(10), now: tripNow(10)) // gap
trip.ingest(nil, now: tripNow(11))
trip.ingest(tripFix(12), now: tripNow(12))
trip.ingest(tripFix(13, 0), now: tripNow(13)) // stationary boundary
trip.ingest(tripFix(14, 0), now: tripNow(14))
precondition(trip.statistics == firstTrip)
trip.pause()
trip.ingest(tripFix(15), now: tripNow(15))
precondition(trip.statistics == firstTrip)
let restoredTrip = try JSONDecoder().decode(DashboardTripStatistics.self, from: JSONEncoder().encode(firstTrip))
precondition(restoredTrip == firstTrip && restoredTrip.isValid)
let tripSnapshot = NativeLiveSnapshot.make(gps: gpsSample(), battery: nil, now: sampleTime, trip: restoredTrip)!
precondition(tripSnapshot.tripDistanceKm == firstTrip.distanceKm && tripSnapshot.tripDurationSec == 2)
precondition(tripSnapshot.maxSpeedKmh == 36 && tripSnapshot.vehicleTripDistanceKm == nil)
trip.reset()
precondition(trip.statistics == DashboardTripStatistics())
trip.ingest(tripFix(16), now: tripNow(16))
precondition(trip.statistics.distanceKm == 0)
print("GPS trip integration, deduplication, gaps, moving time, persistence format and reset fixtures passed.")

let navOrigin = DashboardNavigationPolicy.origin(latitude: 39.99, longitude: 116.48,
    accuracy: 10, observedAt: sampleTime, now: sampleTime)
precondition(navOrigin != nil)
precondition(DashboardNavigationPolicy.origin(latitude: 39.99, longitude: 116.48,
    accuracy: 36, observedAt: sampleTime, now: sampleTime) == nil)
precondition(DashboardNavigationPolicy.origin(latitude: 39.99, longitude: 116.48,
    accuracy: 10, observedAt: sampleTime, now: sampleTime.addingTimeInterval(31)) == nil)
precondition(DashboardNavigationPolicy.origin(latitude: .nan, longitude: 116.48,
    accuracy: 10, observedAt: sampleTime, now: sampleTime) == nil)
let navPoint = navOrigin!
let navStep = NavigationRouteStep(instruction: "测试", roadName: "", orientation: "",
    distanceMeters: 100, durationSeconds: 60, maneuver: .straight, rawAction: "", polyline: [navPoint])
func fixtureRoute(fallback: Bool, distance: Double = 100) -> NavigationRoute {
    NavigationRoute(travelMode: .electrobike, origin: navPoint, destination: navPoint,
        destinationName: "测试", totalDistanceMeters: distance, totalDurationSeconds: 60,
        steps: [navStep], usedLongDistanceFallback: fallback)
}
precondition(DashboardNavigationPolicy.acceptable(fixtureRoute(fallback: false), mode: .electrobike))
precondition(!DashboardNavigationPolicy.acceptable(fixtureRoute(fallback: true), mode: .electrobike))
precondition(!DashboardNavigationPolicy.acceptable(fixtureRoute(fallback: false), mode: .bicycling))
precondition(!DashboardNavigationPolicy.acceptable(fixtureRoute(fallback: false, distance: .nan), mode: .electrobike))
print("Navigation origin freshness, accuracy and mode-specific route policy passed; no live requests.")

let wgsStart = NavigationGeoPoint(latitude: 39.99, longitude: 116.48)
let wgsEnd = NavigationGeoPoint(latitude: 39.991, longitude: 116.48)
let gcjStart = GeoCoordMath.wgs84ToGcj02(wgsStart)
let gcjEnd = GeoCoordMath.wgs84ToGcj02(wgsEnd)
let hudStep = NavigationRouteStep(instruction: "测试直行", roadName: "测试道路", orientation: "",
    distanceMeters: 110, durationSeconds: 40, maneuver: .straight, rawAction: "", polyline: [gcjStart, gcjEnd])
let hudRoute = NavigationRoute(travelMode: .electrobike, origin: gcjStart, destination: gcjEnd,
    destinationName: "测试目的地", totalDistanceMeters: 110, totalDurationSeconds: 40, steps: [hudStep])
let matcher = DashboardNavigationHUD(route: hudRoute, uptime: 100)
let hudFix = DashboardNavigationFix(point: wgsStart, reading: gpsSample(speed: 0), course: nil)
if case .ready(let hud) = matcher.update(fix: hudFix, now: sampleTime, uptime: 100) {
    precondition(hud.destinationName == "测试目的地" && hud.simpleMode)
    var hudSnapshot = stationary
    hudSnapshot.navigation = hud
    let hudRenderer = DashboardRenderer()
    precondition(hudRenderer.renderPixelBuffer(snapshot: hudSnapshot, theme: .cyberSport, screenProfile: .zeehoSixTwoInch) != nil)
} else { fatalError("Fresh on-route fix rejected") }
if case .waiting = matcher.update(fix: hudFix, now: sampleTime.addingTimeInterval(4), uptime: 104) {} else { fatalError("Stale navigation fix accepted") }
if case .waiting = matcher.update(fix: nil, now: sampleTime, uptime: 105) {} else { fatalError("Missing navigation fix accepted") }
let farMatcher = DashboardNavigationHUD(route: hudRoute, uptime: 100)
let far = DashboardNavigationFix(point: .init(latitude: 40.01, longitude: 116.48), reading: gpsSample(speed: 0), course: nil)
if case .rerouteRequired = farMatcher.update(fix: far, now: sampleTime, uptime: 100) {} else { fatalError("Off-route fix accepted") }
print("Native HUD route matching, stale fix rejection, off-route gate and native render fixtures passed.")

let suniuSession = DashboardSuniuReadSession()
let startup = suniuSession.start(at: 100)!
precondition(!startup.isEmpty && startup.allSatisfy { DashboardSuniuReadPolicy.permits($0.data) })
precondition(!DashboardSuniuReadPolicy.permits(Data([0,1,2])))
precondition(DashboardSuniuReadPolicy.checked(startup + [.init(data: Data([0]))]) == nil)
for packet in startup { precondition(suniuSession.noteDispatched(packet.data, uptime: 100)) }
let controllerFrame = MockSuniuFrameBuilder.buildRunRealtimeReply(voltageVolts: 72,
    busCurrentAmps: 12, mosTempC: 35, motorTempC: 40, rpm: 200)
suniuSession.ingest(Data(controllerFrame.prefix(4)), now: sampleTime, uptime: 100.1)
precondition(suniuSession.current(now: sampleTime, uptime: 100.1) == nil)
suniuSession.ingest(Data(controllerFrame.dropFirst(4)), now: sampleTime, uptime: 100.2)
precondition(suniuSession.current(now: sampleTime, uptime: 100.2)?.power == 864)
precondition(suniuSession.current(now: sampleTime, uptime: 100.2)?.rpm == 200)
let controllerPoll = suniuSession.next(at: 101)!
precondition(controllerPoll.allSatisfy { DashboardSuniuReadPolicy.permits($0.data) })
suniuSession.ingest(MockSuniuFrameBuilder.buildFuncGearReply(gearIndex: 1),
    now: sampleTime.addingTimeInterval(2), uptime: 102.2)
precondition(suniuSession.current(now: sampleTime.addingTimeInterval(3.1), uptime: 103.3) == nil)
suniuSession.stop()
precondition(suniuSession.current(now: sampleTime, uptime: 100.2) == nil)
precondition(suniuSession.next(at: 101) == nil)
let positivePack = DashboardBatterySample.validated(source: .zx, observedAt: sampleTime,
    soc: 84, voltage: 72, current: -12, power: -864, flow: .discharging)
let negativePack = DashboardBatterySample.validated(source: .zx, observedAt: sampleTime,
    soc: 84, voltage: 72, current: 12, power: 864, flow: .charging)
let powerPreview = NativeLiveSnapshot.make(gps: gpsSample(), battery: positivePack, now: sampleTime, previewPackDischarge: true)!
precondition(powerPreview.vehiclePowerWatts == 864 && !powerPreview.isSimulated)
precondition(NativeLiveSnapshot.make(gps: gpsSample(), battery: negativePack, now: sampleTime, previewPackDischarge: true) == nil)
precondition(NativeLiveSnapshot.make(gps: gpsSample(), battery: batterySample, now: sampleTime, previewPackDischarge: true) == nil)
precondition(NativeLiveSnapshot.make(gps: nil, battery: positivePack, now: sampleTime, previewPackDischarge: true) == nil)
precondition(NativeLiveSnapshot.make(gps: gpsSample(), battery: positivePack, now: sampleTime.addingTimeInterval(4), previewPackDischarge: true) == nil)
let powerRenderer = DashboardRenderer()
for model in models {
    precondition(powerRenderer.renderPixelBuffer(snapshot: powerPreview, theme: .cyberSport, screenProfile: model.screenProfile) != nil)
}
print("Suniu read-only frame policy, fragmented telemetry, freshness and positive pack preview fixtures passed.")
