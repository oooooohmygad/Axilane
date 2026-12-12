import Foundation

/// The same Zeeho catalog layout is recognized in app resources and in Files.
enum OfflineVehicleAssets {
    static let folderName = "OfflineVehicleModels"
    static let photoSelectionKey = "polaris.vehicle.offlinePhotoID"

    struct Asset: Identifiable {
        let id: String
        let name: String
        let note: String?
        let file: URL
        let bytes: Int
    }

    private struct Manifest: Decodable {
        struct Item: Decodable {
            let id: String
            let name: String
            let note: String?
            let file: String
            let size: Int?
        }

        let items: [Item]
    }

    private static let roots = [
        Bundle.main.resourceURL,
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    ].compactMap { $0?.appendingPathComponent(folderName).appendingPathComponent("models") }

    static let models = load(folder: "pic3d", allowedExtensions: ["glb"])
    static let photos = load(folder: "pic", allowedExtensions: ["png", "jpg", "jpeg", "webp"])

    static func photo(id: String) -> Asset? {
        photos.first { $0.id == id }
    }

    private static func load(folder: String, allowedExtensions: Set<String>) -> [Asset] {
        var seen: Set<String> = []
        var assets: [Asset] = []
        for root in roots {
            let manifest = root.appendingPathComponent(folder + ".json")
            guard let data = try? Data(contentsOf: manifest),
                  let decoded = try? JSONDecoder().decode(Manifest.self, from: data) else { continue }
            let directory = root.appendingPathComponent(folder)
            for item in decoded.items where !seen.contains(item.id) {
                guard item.file.range(of: "^[A-Za-z0-9][A-Za-z0-9_.-]*$", options: .regularExpression) != nil,
                      item.note?.hasPrefix("第三方") != true else { continue }
                let file = directory.appendingPathComponent(item.file)
                guard allowedExtensions.contains(file.pathExtension.lowercased()),
                      let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size > 0, item.size == nil || item.size == size else { continue }
                if folder == "pic3d", !GLBContainer.isValidFile(file) { continue }
                seen.insert(item.id)
                assets.append(Asset(id: item.id, name: item.name, note: item.note, file: file, bytes: size))
            }
        }
        return assets
    }
}
