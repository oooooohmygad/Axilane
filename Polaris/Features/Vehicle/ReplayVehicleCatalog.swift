import Foundation

/// 极核官方 3D 车模目录。
///
/// 车模本体不进仓库：单个 GLB 5–12MB，全部入库会把仓库撑大数倍，
/// 而项目 `.gitignore` 本来就排除 `*.glb`。这里只维护元数据，
/// 首次使用时由 `ReplayVehicleCatalog` 按需下载并落到 `HeroAssetCache.modelsDirectory`，
/// 之后首页和骑行回放共用同一份本地文件。
///
/// 数据来源：极核官方 App 车模库（lswlc33/zeeho-3d-models 转存的官方 GLB 原件）。
/// 根节点约定 `ZEEHO`（车身）+ `Shadow`（接地阴影），model-viewer 的 `vehicleBody()` 靠它认车身。
enum ReplayVehicleCatalog {
    struct Model: Identifiable, Equatable {
        /// 稳定 id，同时作为本地缓存文件的键
        let id: String
        /// 界面显示名
        let name: String
        /// 车型归类，用于车型名匹配
        let series: String
        /// 配色说明
        let finish: String
        /// 文件大小（字节），用于下载进度文案
        let bytes: Int
        /// 优先分发地址
        let primary: URL
        /// 备用地址（CDN 缓存异常时回退官方源）
        let fallback: URL?
        var localFile: URL? = nil

        var sizeText: String {
            String(format: "%.1f MB", Double(bytes) / 1_048_576)
        }
    }

    /// 首页默认展示的车模。AE8 是目录里细节最完整的整车模型。
    static let defaultModelID = "ae8"

    private static let remoteModels: [Model] = [
        Model(
            id: "ae8",
            name: "极核 AE8",
            series: "AE8",
            finish: "银白",
            bytes: 12_922_740,
            primary: URL(string: "https://cdn.jsdelivr.net/gh/lswlc33/zeeho-3d-models@main/models/pic3d/AE8.glb")!,
            fallback: URL(string: "https://raw.githubusercontent.com/lswlc33/zeeho-3d-models/main/models/pic3d/AE8.glb")
        ),
        Model(
            id: "ae6pro",
            name: "极核 AE6 Pro",
            series: "AE6",
            finish: "银灰",
            bytes: 11_037_300,
            primary: URL(string: "https://cdn.jsdelivr.net/gh/lswlc33/zeeho-3d-models@main/models/pic3d/AE6-Pro-ZH4000DT-2A.glb")!,
            fallback: URL(string: "https://raw.githubusercontent.com/lswlc33/zeeho-3d-models/main/models/pic3d/AE6-Pro-ZH4000DT-2A.glb")
        ),
        Model(
            id: "ae4max2plus-silver",
            name: "极核 AE4 MAX2+",
            series: "AE4",
            finish: "银灰",
            bytes: 6_226_708,
            primary: URL(string: "https://cdn.jsdelivr.net/gh/lswlc33/zeeho-3d-models@main/models/pic3d/AE4-MAX2plus-ZH3500DT-2A.glb")!,
            fallback: URL(string: "https://raw.githubusercontent.com/lswlc33/zeeho-3d-models/main/models/pic3d/AE4-MAX2plus-ZH3500DT-2A.glb")
        ),
        Model(
            id: "ae4max2plus-black",
            name: "极核 AE4 MAX2+（黑）",
            series: "AE4",
            finish: "曜石黑",
            bytes: 6_246_188,
            primary: URL(string: "https://oss-cfmoto.zeehoev.com/uploads/zeeho-client-pc/model3d/1787623152893.glb")!,
            fallback: URL(string: "https://raw.githubusercontent.com/lswlc33/zeeho-3d-models/main/models/pic3d/AE4-MAX2plus-ZH3500DT-2-black.glb")
        ),
        Model(
            id: "ae4max2plus-gray",
            name: "极核 AE4 MAX2+（灰）",
            series: "AE4",
            finish: "深空灰",
            bytes: 6_236_644,
            primary: URL(string: "https://cdn.jsdelivr.net/gh/lswlc33/zeeho-3d-models@main/models/pic3d/AE4-MAX2plus-ZH3500DT-2-gray.glb")!,
            fallback: URL(string: "https://raw.githubusercontent.com/lswlc33/zeeho-3d-models/main/models/pic3d/AE4-MAX2plus-ZH3500DT-2-gray.glb")
        ),
        Model(
            id: "ae3pro",
            name: "极核 AE3 Pro",
            series: "AE3",
            finish: "白色",
            bytes: 7_069_348,
            primary: URL(string: "https://cdn.jsdelivr.net/gh/lswlc33/zeeho-3d-models@main/models/pic3d/AE3-Pro-ZH1300DT-6.glb")!,
            fallback: URL(string: "https://raw.githubusercontent.com/lswlc33/zeeho-3d-models/main/models/pic3d/AE3-Pro-ZH1300DT-6.glb")
        ),
        Model(
            id: "ae2pro",
            name: "极核 AE2 Pro",
            series: "AE2",
            finish: "银灰",
            bytes: 8_322_980,
            primary: URL(string: "https://cdn.jsdelivr.net/gh/lswlc33/zeeho-3d-models@main/models/pic3d/AE2-Pro-ZH1600DT-4.glb")!,
            fallback: URL(string: "https://raw.githubusercontent.com/lswlc33/zeeho-3d-models/main/models/pic3d/AE2-Pro-ZH1600DT-4.glb")
        )
    ]

    static let models: [Model] = {
        let local = OfflineVehicleAssets.models
        var catalog = remoteModels.map { original in
            var model = original
            let filenames = [model.primary.lastPathComponent, model.fallback?.lastPathComponent]
            model.localFile = local.first { filenames.contains($0.file.lastPathComponent) }?.file
            return model
        }
        let mapped = Set(catalog.compactMap { $0.localFile?.lastPathComponent })
        for asset in local where !mapped.contains(asset.file.lastPathComponent) {
            let series = asset.name.split(separator: " ").first.map(String.init) ?? asset.name
            catalog.append(Model(id: asset.id, name: asset.name, series: series,
                                 finish: asset.note ?? "", bytes: asset.bytes,
                                 primary: asset.file, fallback: nil, localFile: asset.file))
        }
        return catalog
    }()

    static func model(id: String) -> Model? {
        models.first { $0.id == id }
    }

    /// 骑行回放固定使用的车模。随包分发（AE8.glb），离线可用。
    /// 找不到目录项时用同 id 的占位模型，仍指向包内文件。
    static var replayModel: Model {
        model(id: defaultModelID) ?? Model(
            id: defaultModelID,
            name: "AE8",
            series: "AE8",
            finish: "银白",
            bytes: 0,
            primary: URL(string: "https://cdn.jsdelivr.net/gh/lswlc33/zeeho-3d-models@main/models/pic3d/AE8.glb")!,
            fallback: nil
        )
    }

    /// 按车型名自动挑一个最接近的内置车模：先按车系（AE8/AE6/AE4...）匹配，
    /// 匹配不到时用默认 AE8，保证首页和回放永远有 3D 车可展示。
    static func model(matching modelName: String?) -> Model {
        let normalized = (modelName ?? "").lowercased()
        if !normalized.isEmpty {
            // 长串优先，避免 "ae4i" 先命中 "ae4"
            for series in ["ae8", "ae7", "ae6", "ae5", "ae4", "ae3", "ae2"] where normalized.contains(series) {
                if let hit = models.first(where: { $0.series.lowercased() == series }) {
                    return hit
                }
            }
        }
        return model(id: defaultModelID) ?? models[0]
    }
}
