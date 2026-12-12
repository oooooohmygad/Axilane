import Foundation

/// 3D 车模选择与本地缓存。
///
/// 首页和骑行回放共用同一个选择结果和同一份本地文件，避免两处各下一份：
/// 1. 用户没选过时，按车型名自动匹配（见 `ReplayVehicleCatalog.model(matching:)`）；
/// 2. 用户点选后，选择结果持久化，重启后保持；
/// 3. 文件按 model id 落在 `HeroAssetCache.modelsDirectory`，下载成功后直接复用。
@MainActor
enum ReplayVehicleStore {
    private static let defaultsKey = "polaris.replay.selectedModelID"
    static let preferCatalogKey = "polaris.vehicle.useSelectedCatalogModel"

    static var prefersCatalog: Bool { UserDefaults.standard.bool(forKey: preferCatalogKey) }

    static func resetSelection() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }
    private static var downloads: [String: Task<URL?, Never>] = [:]
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 18
        return URLSession(configuration: config)
    }()

    /// 当前选中的车模。没有显式选择时按车型名推断，不写回默认值。
    static func selected(modelName: String?) -> ReplayVehicleCatalog.Model {
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let hit = ReplayVehicleCatalog.model(id: raw) {
            return hit
        }
        return ReplayVehicleCatalog.model(matching: modelName)
    }

    static func select(_ model: ReplayVehicleCatalog.Model) {
        UserDefaults.standard.set(model.id, forKey: defaultsKey)
    }

    /// 已在磁盘上的文件。命中即用，不发网络请求。
    static func cachedFile(for model: ReplayVehicleCatalog.Model) -> URL? {
        if let local = model.localFile, GLBContainer.isValidFile(local) { return local }
        return fileCandidates(for: model).first(where: GLBContainer.isValidFile)
    }

    /// 首页、选车面板和回放共享一次下载，磁盘上已有的旧版文件仍可使用。
    static func file(for model: ReplayVehicleCatalog.Model) async -> URL? {
        if let hit = cachedFile(for: model) { return hit }
        if let existing = downloads[model.id] { return await existing.value }

        let task = Task { await download(model) }
        downloads[model.id] = task
        let result = await task.value
        downloads[model.id] = nil
        return result
    }

    // MARK: - 内部

    private static func fileCandidates(for model: ReplayVehicleCatalog.Model) -> [URL] {
        let dir = HeroAssetCache.modelsDirectory
        return [
            dir.appendingPathComponent("catalog-\(model.id).glb"),
            // 早期手动落盘的历史命名，保留兼容
            dir.appendingPathComponent("\(model.id).glb")
        ]
    }

    private static func download(_ model: ReplayVehicleCatalog.Model) async -> URL? {
        let target = fileCandidates(for: model)[0]
        let endpoints = [model.primary] + [model.fallback].compactMap { $0 }.filter { $0 != model.primary }
        for endpoint in endpoints {
            do {
                let (temporaryFile, response) = try await session.download(from: endpoint)
                defer { try? FileManager.default.removeItem(at: temporaryFile) }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      GLBContainer.isValidFile(temporaryFile) else { continue }
                let data = try Data(contentsOf: temporaryFile, options: .mappedIfSafe)
                try data.write(to: target, options: .atomic)
                return target
            } catch {
                continue
            }
        }
        return nil
    }
}
