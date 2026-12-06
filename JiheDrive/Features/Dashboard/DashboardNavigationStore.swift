#if canImport(NinebotDashCore)
import Foundation
import CoreLocation
import Security
import SwiftUI
import NinebotDashCore

/// User-provided Web Service key. Never read the original vehicle geocoder's credentials.
private enum DashboardAmapKey {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.hanlin.axilane.dashboard.amap",
        kSecAttrAccount as String: "web-service-key"
    ]
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let key = String(data: data, encoding: .utf8),
              AmapWebServiceClient.isPlausibleKey(key) else { return nil }
        return key
    }
    static func save(_ key: String) -> Bool {
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
    static func clear() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

/// Foreground route planning session. No automatic location uploads, no persistent routes,
/// no live guidance or background location. All requests initiated by an explicit button.
@MainActor
final class DashboardNavigationStore: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var keyConfigured = DashboardAmapKey.read() != nil
    @Published private(set) var status = "请输入目的地"
    @Published private(set) var busy = false
    @Published private(set) var locating = false
    @Published private(set) var results: [NavigationPOI] = []
    @Published private(set) var routes: [NavigationRoute] = []
    @Published private(set) var destination: NavigationPOI?
    @Published private(set) var originReady = false
    @Published var mode: NavigationTravelMode = .electrobike
    private let client = AmapWebServiceClient()
    private let manager = CLLocationManager()
    private var fix: CLLocation?
    private var task: Task<Void, Never>?
    private var locationTimeout: Task<Void, Never>?
    private var generation = UUID()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.allowsBackgroundLocationUpdates = false
    }

    private var origin: NavigationGeoPoint? {
        guard let fix else { return nil }
        return DashboardNavigationPolicy.origin(latitude: fix.coordinate.latitude,
            longitude: fix.coordinate.longitude, accuracy: fix.horizontalAccuracy,
            observedAt: fix.timestamp, now: Date())
    }

    func requestOrigin() {
        guard !busy, !locating else { return }
        fix = nil
        originReady = false
        routes = []
        locating = true
        status = "等待有效定位"
        locationTimeout?.cancel()
        locationTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled, let self, self.locating else { return }
            self.endLocation("定位等待超时，请重试")
        }
        updateAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard locating else { return }
        updateAuthorization()
    }

    private func updateAuthorization() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        case .denied, .restricted: endLocation("请在系统设置中允许定位")
        @unknown default: endLocation("定位状态未知")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard locating, let latest = locations.last else { return }
        fix = latest
        guard origin != nil else { fix = nil; return }
        originReady = true
        endLocation("起点已获取 · 30秒内可规划路线")
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard locating else { return }
        if (error as? CLError)?.code == .locationUnknown { return }
        endLocation("定位不可用，请重试")
    }

    private func endLocation(_ message: String) {
        manager.stopUpdatingLocation()
        locationTimeout?.cancel()
        locationTimeout = nil
        locating = false
        status = message
    }

    func validateAndSave(_ input: String) {
        guard !busy, !locating else { return }
        let key = AmapWebServiceClient.normalizedKey(input)
        guard AmapWebServiceClient.isPlausibleKey(key) else { status = "高德 Web 服务 Key 格式无效"; return }
        run("验证地点搜索及骑行算路权限") { [weak self] id in
            guard let self else { return }
            try await self.client.validateKey(key)
            guard self.current(id) else { return }
            let saved = DashboardAmapKey.save(key)
            self.keyConfigured = DashboardAmapKey.read() != nil
            if saved && DashboardAmapKey.read() == key {
                self.results = []; self.routes = []; self.destination = nil
                self.status = "Key 已验证并保存在本机"
            } else {
                self.status = "Key 验证通过，但本机保存失败"
            }
        }
    }

    func clearKey() {
        guard !busy, !locating else { return }
        if DashboardAmapKey.clear() {
            keyConfigured = false
            results = []; routes = []; destination = nil
            status = "已清除高德 Key"
        } else { status = "无法清除 Key，请重试" }
    }

    func search(_ input: String) {
        guard !busy, !locating else { return }
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 100, let key = DashboardAmapKey.read() else {
            status = "请配置 Key 并输入有效目的地"; return
        }
        let near = origin
        results = []; routes = []; destination = nil
        run("正在搜索目的地") { [weak self] id in
            guard let self else { return }
            let values = try await self.client.searchPlaceText(key: key, keywords: query, nearGcj02: near)
            guard self.current(id) else { return }
            self.results = Array(values.prefix(25))
            self.status = values.isEmpty ? "未找到目的地" : "请选择目的地"
        }
    }

    func select(_ poi: NavigationPOI) {
        guard !busy, !locating else { return }
        destination = poi; routes = []
        status = origin == nil ? "请获取当前起点" : "可规划路线"
    }

    func plan() {
        guard !busy, !locating, let destination, let key = DashboardAmapKey.read() else { return }
        guard let origin else {
            originReady = false
            status = "起点已失效，请重新定位"
            return
        }
        let mode = mode
        routes = []
        run("正在规划路线") { [weak self] id in
            guard let self else { return }
            let values = try await self.client.planRouteOptions(key: key,
                originGcj02: origin, destinationGcj02: destination.coordinate,
                destinationName: destination.name, mode: mode,
                avoidHighwayForMotorcycle: true, maxAlternatives: 3, allowLongDistanceFallback: false)
            guard self.current(id) else { return }
            self.routes = Array(values.filter { DashboardNavigationPolicy.acceptable($0, mode: mode) }.prefix(3))
            self.status = self.routes.isEmpty ? "没有符合当前模式的路线" : "请选择路线预览"
        }
    }

    func cancel() {
        generation = UUID()
        task?.cancel(); task = nil
        busy = false
        endLocation("请输入目的地")
        fix = nil; originReady = false
        results = []; routes = []; destination = nil
    }

    func clearRoutes() { routes = [] }

    private func current(_ id: UUID) -> Bool { generation == id && !Task.isCancelled }

    private func run(_ message: String, action: @escaping @MainActor (UUID) async throws -> Void) {
        guard !busy, !locating else { return }
        let id = UUID(); generation = id; busy = true; status = message
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == id { self.busy = false; self.task = nil } }
            do { try await action(id) }
            catch {
                guard self.current(id) else { return }
                // Never show raw URLs, key or provider payload.
                self.status = (error as? AmapNavigationError)?.errorDescription ?? "地图请求失败，请稍后重试"
            }
        }
    }
}
#endif
