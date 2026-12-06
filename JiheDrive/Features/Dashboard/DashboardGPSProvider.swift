#if canImport(NinebotDashCore)
import CoreLocation
import SwiftUI

/// Foreground-only, explicit opt-in GPS. Coordinates are neither retained nor uploaded.
/// Session tokens prevent a cancelled old render task from stopping a newer task.
@MainActor
final class DashboardGPSProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var token: UUID?
    @Published private(set) var reading: DashboardGPSReading?
    @Published private(set) var status = "未启用手机测速"

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.allowsBackgroundLocationUpdates = false
    }

    func start() -> UUID {
        let id = UUID()
        token = id
        reading = nil
        updateAuthorization()
        return id
    }

    func stop(_ id: UUID) {
        guard token == id else { return }
        token = nil
        manager.stopUpdatingLocation()
        reading = nil
        status = "未启用手机测速"
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard token != nil else { return }
        updateAuthorization()
    }

    private func updateAuthorization() {
        switch manager.authorizationStatus {
        case .notDetermined:
            status = "等待定位授权"
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            status = "等待有效 GPS 速度"
            manager.startUpdatingLocation()
        case .denied, .restricted:
            manager.stopUpdatingLocation()
            reading = nil
            status = "定位权限未开启"
        @unknown default:
            reading = nil
            status = "定位状态未知"
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard token != nil, let latest = locations.last else { return }
        let value = DashboardGPSReading(observedAt: latest.timestamp,
            speedMetersPerSecond: latest.speed, horizontalAccuracy: latest.horizontalAccuracy,
            speedAccuracy: latest.speedAccuracy)
        reading = value.speed(at: Date()) == nil ? nil : value
        status = reading == nil ? "GPS 速度暂不可用" : "手机 GPS 已就绪"
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard token != nil else { return }
        reading = nil
        status = "GPS 暂不可用"
    }
}
#endif
