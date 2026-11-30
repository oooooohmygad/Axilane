import Foundation
import CryptoKit

// MARK: - 版本清单（服务器 /jihedrive/latest.json）

/// 服务器版本清单：每次发版由 publish 脚本重新生成。
/// build 号与 CFBundleVersion 一致（ship.py 自增），比较只看 build。
struct AppUpdateManifest: Codable, Equatable {
    let schemaVersion: Int
    let product: String
    let version: String
    let build: Int
    let minimumOSVersion: String
    let ipaName: String
    let size: Int64
    let sha256: String
    let notes: String
    let publishedAt: String?

    var isValid: Bool {
        guard schemaVersion == 1, product == "JiheDrive", build > 0 else { return false }
        guard !version.isEmpty, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard ipaName.lowercased().hasSuffix(".ipa"), !ipaName.contains("/"), !ipaName.contains("\\") else { return false }
        guard size > 0, size <= 500 * 1024 * 1024 else { return false }
        guard sha256.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return false }
        return true
    }
}

// MARK: - 检查节奏（24h 一次自动检查；失败 15 分钟后重试；可忽略某版本）

struct AppUpdatePolicy {
    static let interval: TimeInterval = 24 * 60 * 60
    private let prefix = "app.update.policy."
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func shouldAutoCheck(now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        let retry = defaults.double(forKey: prefix + "retry")
        let snooze = defaults.double(forKey: prefix + "snooze")
        let checked = defaults.double(forKey: prefix + "checked")
        return now >= retry && now >= snooze && (now < checked || now - checked >= Self.interval)
    }
    func recordSuccess(now: TimeInterval = Date().timeIntervalSince1970) {
        defaults.set(now, forKey: prefix + "checked")
        defaults.removeObject(forKey: prefix + "retry")
    }
    func recordFailure(now: TimeInterval = Date().timeIntervalSince1970) {
        defaults.set(now + 15 * 60, forKey: prefix + "retry")
    }
    func snooze(now: TimeInterval = Date().timeIntervalSince1970) {
        defaults.set(now + Self.interval, forKey: prefix + "snooze")
    }
    func ignore(build: Int) {
        defaults.set(String(build), forKey: prefix + "ignoredBuild")
    }
    func isIgnored(build: Int) -> Bool {
        defaults.string(forKey: prefix + "ignoredBuild") == String(build)
    }
}

// MARK: - 更新服务

/// 应用内在线更新（自建服务器，参考 CarWithin AppReleaseService）：
/// 1. 拉取 {server}/latest.json 校验清单；
/// 2. build 大于本机 CFBundleVersion 即视为有新版；
/// 3. 流式下载 IPA（进度/大小/SHA-256/ZIP 头四重校验）；
/// 4. 未签名 IPA 无法走 itms-services 直接安装（与 CarWithin 同一约束），
///    下载完成后分享给签名工具（爱思助手/SideStore 等）安装。
@MainActor
final class AppUpdateService: ObservableObject {
    static let shared = AppUpdateService()

    enum Phase: Equatable {
        case idle
        case checking
        case upToDate(local: Int, remote: Int)
        case available(AppUpdateManifest)
        case downloading(progress: Double, received: Int64, total: Int64)
        case downloaded(fileURL: URL, manifest: AppUpdateManifest)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var currentManifest: AppUpdateManifest?
    /// 历史版本列表（服务器 history.json， newest 在前；加载失败静默为空）
    @Published private(set) var history: [AppUpdateManifest] = []
    /// 自动检查发现新版时置 true，RootView 据此弹更新页（手动检查不打扰）
    @Published var offerSheet = false

    private var downloadTask: Task<Void, Never>?
    private var pendingManifest: AppUpdateManifest?
    private let policy = AppUpdatePolicy()

    private init() {}

    // MARK: 配置

    /// 更新服务器地址（设置页可改，无需重新编译）
    static var serverBaseURL: String {
        get {
            let stored = UserDefaults.standard.string(forKey: "app.update.server")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (stored?.isEmpty == false) ? stored! : "http://8.141.3.227/jihedrive"
        }
        set { UserDefaults.standard.set(newValue, forKey: "app.update.server") }
    }

    static var installedBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }
    static var installedVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    private static var manifestURL: URL {
        URL(string: serverBaseURL.trimmingCharacters(in: .whitespaces)
            .appending("/latest.json"))!
    }
    private static func ipaURL(_ name: String) -> URL {
        URL(string: serverBaseURL.trimmingCharacters(in: .whitespaces)
            .appending("/").appending(name))!
    }

    // MARK: 检查

    /// 启动自动检查：受 24h 节奏 + 忽略版本约束，发现新版弹全局更新页
    func autoCheckIfNeeded() async {
        guard policy.shouldAutoCheck() else { return }
        await performCheck(manual: false)
    }

    /// 手动检查（无条件，结果在更新页里展示，不弹全局页）
    func manualCheck() async {
        await performCheck(manual: true)
    }

    private func performCheck(manual: Bool) async {
        // 下载中不打断；已知新版时手动检查改为重新校验清单
        if case .downloading = phase { return }
        phase = .checking
        do {
            var request = URLRequest(url: Self.manifestURL,
                                     cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: 15)
            request.setValue("JiheDrive-iOS", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw AppUpdateError.invalid("响应异常")
            }
            guard http.statusCode == 200 else {
                throw AppUpdateError.invalid("服务器返回 \(http.statusCode)")
            }
            guard data.count <= 128 * 1024 else {
                throw AppUpdateError.invalid("清单文件异常")
            }
            let manifest = try JSONDecoder().decode(AppUpdateManifest.self, from: data)
            guard manifest.isValid else {
                throw AppUpdateError.invalid("版本清单无效")
            }
            policy.recordSuccess()
            if manifest.build > Self.installedBuild {
                currentManifest = manifest
                phase = .available(manifest)
                // 自动检查且用户没忽略过这个版本 → 弹全局更新页；手动检查不打扰
                if !manual, !policy.isIgnored(build: manifest.build) {
                    offerSheet = true
                }
            } else {
                currentManifest = nil
                phase = .upToDate(local: Self.installedBuild, remote: manifest.build)
            }
        } catch let error as AppUpdateError {
            policy.recordFailure()
            phase = .failed(error.localizedDescription)
        } catch {
            policy.recordFailure()
            phase = .failed("连接更新服务器失败：\(error.localizedDescription)")
        }
    }

    // MARK: 历史版本

    /// 拉取历史版本清单（辅助内容，失败静默；每次进入更新页都刷新）
    func loadHistory() async {
        let url = URL(string: Self.serverBaseURL.trimmingCharacters(in: .whitespaces)
            .appending("/history.json"))
        guard let url else { return }
        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: 12)
            request.setValue("JiheDrive-iOS", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  data.count <= 512 * 1024 else { return }
            let entries = try JSONDecoder().decode([AppUpdateManifest].self, from: data)
            history = entries
                .filter { $0.isValid }
                .sorted { $0.build > $1.build }
        } catch {
            // 历史列表拉不到不影响检查/下载，静默即可
        }
    }

    // MARK: 下载

    func startDownload() {
        guard case .available(let manifest) = phase, downloadTask == nil else { return }
        let url = Self.ipaURL(manifest.ipaName)
        pendingManifest = manifest
        phase = .downloading(progress: 0, received: 0, total: manifest.size)
        downloadTask = Task { [weak self] in
            await self?.performDownload(url: url, manifest: manifest)
            self?.downloadTask = nil
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        if case .downloading = phase {
            phase = pendingManifest.map { Phase.available($0) } ?? .idle
        }
    }

    /// 删除已下载的安装包
    func clearDownload() {
        guard case .downloaded(let url, let manifest) = phase else { return }
        try? FileManager.default.removeItem(at: url)
        phase = .available(manifest)
    }

    private func performDownload(url: URL, manifest: AppUpdateManifest) async {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("JiheDrive-update-\(manifest.build).ipa")
        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: 60)
            request.setValue("JiheDrive-iOS", forHTTPHeaderField: "User-Agent")
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw AppUpdateError.invalid("下载响应异常")
            }
            guard http.statusCode == 200 else {
                throw AppUpdateError.invalid("服务器返回 \(http.statusCode)，请稍后重试")
            }
            try? FileManager.default.removeItem(at: tmp)
            FileManager.default.createFile(atPath: tmp.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tmp)
            defer { try? handle.close() }

            var digest = SHA256()
            var received: Int64 = 0
            var buffer = Data()
            buffer.reserveCapacity(1 << 20)
            var lastReport = Date()
            var magicChecked = false
            for try await byte in bytes {
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: tmp)
                    return
                }
                buffer.append(byte)
                guard buffer.count >= 1 << 20 else { continue }
                if !magicChecked {
                    guard buffer.starts(with: [0x50, 0x4B, 0x03, 0x04]) else {
                        throw AppUpdateError.invalid("文件不是有效的 IPA 包")
                    }
                    magicChecked = true
                }
                digest.update(data: buffer)
                received += Int64(buffer.count)
                handle.write(buffer)
                buffer.removeAll(keepingCapacity: true)
                let now = Date()
                if now.timeIntervalSince(lastReport) >= 0.1 {
                    lastReport = now
                    phase = .downloading(progress: manifest.size > 0 ? min(1, Double(received) / Double(manifest.size)) : 0,
                                         received: received, total: manifest.size)
                }
            }
            if !buffer.isEmpty {
                if !magicChecked {
                    guard buffer.starts(with: [0x50, 0x4B, 0x03, 0x04]) else {
                        throw AppUpdateError.invalid("文件不是有效的 IPA 包")
                    }
                }
                digest.update(data: buffer)
                received += Int64(buffer.count)
                handle.write(buffer)
            }
            guard received == manifest.size else {
                try? FileManager.default.removeItem(at: tmp)
                throw AppUpdateError.sizeMismatch
            }
            let actual = digest.finalize().map { String(format: "%02x", $0) }.joined()
            guard actual == manifest.sha256 else {
                try? FileManager.default.removeItem(at: tmp)
                throw AppUpdateError.checksum
            }
            // 落到 Documents/updates，分享面板与「文件」App 都能取到
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("updates", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let target = dir.appendingPathComponent(manifest.ipaName)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: tmp, to: target)
            phase = .downloaded(fileURL: target, manifest: manifest)
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: tmp)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            phase = .failed(error.localizedDescription)
        }
    }
}

enum AppUpdateError: LocalizedError {
    case invalid(String)
    case checksum
    case sizeMismatch

    var errorDescription: String? {
        switch self {
        case .invalid(let what): return what
        case .checksum: return "文件校验失败，请重新下载"
        case .sizeMismatch: return "下载文件大小异常，请重新下载"
        }
    }
}
