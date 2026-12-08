import Foundation

/// 3D 车模选择与本地缓存。
///
/// 首页和骑行回放共用同一个选择结果和同一份本地文件，避免两处各下一份：
/// 1. 用户没选过时，按车型名自动匹配（见 `ReplayVehicleCatalog.model(matching:)`）；
/// 2. 用户点选后，选择结果持久化，重启后保持；
/// 3. 文件按 model id 落在 `HeroAssetCache.modelsDirectory`，下载成功后直接复用。
enum ReplayVehicleStore {
    private static let defaultsKey = "axilane.replay.selectedModelID"
    private static let cache = NSCache<NSString, NSURL>()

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
        cache.removeAllObjects()
    }

    /// 已在磁盘上的文件。命中即用，不发网络请求。
    static func cachedFile(for model: ReplayVehicleCatalog.Model) -> URL? {
        if let hit = cache.object(forKey: model.id as NSString) { return hit as URL }
        for url in fileCandidates(for: model) where isUsable(url) {
            cache.setObject(url as NSURL, forKey: model.id as NSString)
            return url
        }
        return nil
    }

    /// 取车模文件；没有就下载。先打主地址，失败回退备用地址。
    /// 返回 nil 表示两条线路都失败，调用方应继续用 2D 车图兜底。
    static func file(
        for model: ReplayVehicleCatalog.Model,
        progress: ((Double) -> Void)? = nil
    ) async -> URL? {
        if let hit = cachedFile(for: model) { return hit }

        var endpoints = [model.primary]
        if let fallback = model.fallback, fallback != model.primary {
            endpoints.append(fallback)
        }
        for endpoint in endpoints {
            if let file = await download(endpoint, model: model, progress: progress) {
                cache.setObject(file as NSURL, forKey: model.id as NSString)
                return file
            }
        }
        return nil
    }

    /// 预下载：进车辆页时先把当前车模备好，回放页打开就能直接用。
    static func prewarm(modelName: String?) {
        let model = selected(modelName: modelName)
        if cachedFile(for: model) != nil { return }
        Task(priority: .utility) {
            _ = await file(for: model)
        }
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

    private static func isUsable(_ url: URL) -> Bool {
        guard let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int else {
            return false
        }
        // 官网错误页也可能返回 200；用最小体积过滤掉半截文件
        return size > 1_024
    }

    private static func download(
        _ remote: URL,
        model: ReplayVehicleCatalog.Model,
        progress: ((Double) -> Void)?
    ) async -> URL? {
        var request = URLRequest(url: remote)
        request.timeoutInterval = 60
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (temp, response) = try await URLSession.shared.download(for: request)
            guard let http = response as? HTTPURLResponse, (200..<400).contains(http.statusCode) else {
                try? FileManager.default.removeItem(at: temp)
                return nil
            }
            let expected = http.expectedContentLength
            let actual = (try? FileManager.default.attributesOfItem(atPath: temp.path)[.size] as? Int) ?? 0
            // 只做粗粒度校验：CDN 出错时常返回几百字节的错误页
            guard actual > 1_024 else {
                try? FileManager.default.removeItem(at: temp)
                return nil
            }
            if expected > 1_024, Double(actual) < Double(expected) * 0.5 {
                try? FileManager.default.removeItem(at: temp)
                return nil
            }
            progress?(1)

            let target = fileCandidates(for: model)[0]
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try FileManager.default.moveItem(at: temp, to: target)
            HeroAssetCache.rememberGLB(target, vin: model.id)
            return target
        } catch {
            return nil
        }
    }
}
