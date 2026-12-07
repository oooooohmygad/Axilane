import Foundation
import CryptoKit

// MARK: - Axilane 独立版本清单

/// 版本信息现在来自 GitHub Release（2026-12-01 起在线更新全面走 GitHub，
/// 自建服务器 8.141.3.227 退役）：
/// - 检查源：GET {api}/releases/latest（api.github.com，公开仓库匿名可读）
/// - tag 格式 v<版本>-b<构建>（如 v1.5.7-b295），比较只看 build
/// - 发版说明在 Release body（gh_release.py 会在末尾附加机器可读的
///   SHA256/size 元数据注释）；Axilane 必须携带有效 SHA256
/// - IPA 下载地址取 Release 附件的 browser_download_url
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
    /// IPA 附件直链（GitHub/Gitee 的 browser_download_url；下载优先用这个，
    /// GitHub 源另有 latest 固定名直链兜底，Gitee 无固定直链机制必须有它）
    let assetURL: String?

    var isValid: Bool {
        guard schemaVersion == 1, product == "Axilane", build > 0, hasDigest else { return false }
        guard !version.isEmpty, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard ipaName.lowercased().hasSuffix(".ipa"), !ipaName.contains("/"), !ipaName.contains("\\") else { return false }
        guard size > 0, size <= 500 * 1024 * 1024 else { return false }
        // SHA 由 gh_release.py 写进 Release body；旧 Release 没有时为全 0，
        // 全 0 表示「无 SHA 元数据」，Axilane 拒绝该清单
        guard sha256.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return false }
        return true
    }

    /// 全 0 = Release body 未携带 SHA 元数据
    var hasDigest: Bool { !sha256.allSatisfy { $0 == "0" } }
}

/// GitHub Release API 载荷（只取需要的字段）
private struct GitHubReleasePayload: Decodable {
    let tagName: String
    let body: String?
    let publishedAt: String?
    let assets: [Asset]

    struct Asset: Decodable {
        let name: String
        /// GitHub 有、Gitee 没有（Gitee assets 只回 name + browser_download_url），
        /// 缺失时从 body 的机器可读元数据解析
        let size: Int64?
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name, size
            case browserDownloadURL = "browser_download_url"
        }
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case publishedAt = "published_at"
        case assets
    }
}

// MARK: - 更新源

/// 更新源：自动（GitHub 失败自动换 Gitee）/ 锁定 GitHub / 锁定 Gitee（国内直连快）。
/// Gitee 源 = 公开仓库的 Releases（API v5 字段与 GitHub 对齐，解析复用同一套）。
enum UpdateSource: String, CaseIterable {
    case auto
    case github
    case gitee

    var title: String {
        switch self {
        case .auto: return "自动"
        case .github: return "GitHub"
        case .gitee: return "Gitee（国内快）"
        }
    }
}

/// 单个更新源端点（Releases API 根，匿名可读）
struct UpdateEndpoint {
    let label: String
    let apiBase: String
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

/// 应用内在线更新（GitHub Releases 源）：
/// 1. 拉取 GitHub Releases latest，解析三段式 tag v<版本> 及 Release 元数据构建号；
/// 2. build 大于本机 CFBundleVersion 即视为有新版；
/// 3. 流式下载 Axilane IPA 附件（进度/大小/必需 SHA-256/ZIP 头校验）；
/// 4. 未签名 IPA 无法走 itms-services 直接安装，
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
    /// 历史版本列表（GitHub Releases 最近若干条，newest 在前；加载失败静默为空）
    @Published private(set) var history: [AppUpdateManifest] = []
    /// 自动检查发现新版时置 true，RootView 据此弹更新页（手动检查不打扰）
    @Published var offerSheet = false
    /// 本次检查实际生效的更新源（auto 模式下 GitHub 失败会切 Gitee，UI 显示用）
    @Published private(set) var activeSourceLabel: String?

    private var downloadTask: Task<Void, Never>?
    private var pendingManifest: AppUpdateManifest?
    private let policy = AppUpdatePolicy()
    /// 「我的」页入口卡自动检查的节流时间戳（内存即可，进程重启归零多查一次无妨）
    private var lastCardCheckAt: TimeInterval = 0

    private init() {}

    // MARK: 配置

    // Staging product: never check/download the original author's IPA as an Axilane update.
    private static let productUpdatesEnabled = false
    private static let githubRepo = "" // No independent release repository approved yet.

    /// 默认更新源：GitHub 下载仓库的 API 根（公开仓库匿名可读）
    private static let githubAPIBase = "https://api.github.com/repos/\(githubRepo)"

    /// Gitee 下载仓库（owner/repo，公开）。独立发布源未配置；
    /// 不同账号在更新页「更新源 → 高级」里改，存 UserDefaults，无需重新编译。
    static var giteeRepo: String {
        get {
            let stored = UserDefaults.standard.string(forKey: "app.update.gitee.repo")?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return productUpdatesEnabled ? stored : ""
        }
        set { UserDefaults.standard.set(newValue, forKey: "app.update.gitee.repo") }
    }

    private static var giteeAPIBase: String {
        "https://gitee.com/api/v5/repos/\(giteeRepo)"
    }

    /// 用户选定的更新源（auto/github/gitee，存 UserDefaults）
    static var updateSource: UpdateSource {
        get {
            UpdateSource(rawValue: UserDefaults.standard.string(forKey: "app.update.source") ?? "") ?? .auto
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "app.update.source") }
    }

    /// 按选定源组成端点尝试序列；auto = GitHub 优先、失败换 Gitee。
    /// GitHub 端点走 serverBaseURL（默认官方地址，长按更新页可自定义 API 根）。
    private static var endpoints: [UpdateEndpoint] {
        guard productUpdatesEnabled else { return [] }
        switch updateSource {
        case .github:
            return [UpdateEndpoint(label: "GitHub", apiBase: serverBaseURL)]
        case .gitee:
            return [UpdateEndpoint(label: "Gitee", apiBase: giteeAPIBase)]
        case .auto:
            return [UpdateEndpoint(label: "GitHub", apiBase: serverBaseURL),
                    UpdateEndpoint(label: "Gitee", apiBase: giteeAPIBase)]
        }
    }

    /// 自定义 GitHub API 根（长按更新页状态区可改，无需重新编译）。
    /// 旧版曾存 8.141.3.227 自建服务器地址：服务器已退役，读到旧值直接迁移回默认。
    /// 注意：这是「锁定 GitHub 源时的 API 根」高级配置；Gitee 仓库另有 giteeRepo 配置。
    static var serverBaseURL: String {
        get {
            guard productUpdatesEnabled else { return "" }
            let defaults = UserDefaults.standard
            let stored = defaults.string(forKey: "app.update.server")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let stored, stored.isEmpty == false,
               stored.lowercased().contains("github.com"),
               stored.lowercased().hasPrefix("https://") {
                return stored
            }
            if stored != nil, stored?.isEmpty == false {
                // 旧服务器地址等历史脏数据：清掉，回归默认 GitHub 源
                defaults.removeObject(forKey: "app.update.server")
            }
            return githubAPIBase
        }
        set { UserDefaults.standard.set(newValue, forKey: "app.update.server") }
    }

    static var installedBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }
    static var installedVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    // MARK: 检查

    /// 启动自动检查：受 24h 节奏 + 忽略版本约束，发现新版弹全局更新页
    func autoCheckIfNeeded() async {
        guard Self.productUpdatesEnabled else { return }
        guard policy.shouldAutoCheck() else { return }
        await performCheck(manual: false)
    }

    /// 手动检查（无条件，结果在更新页里展示，不弹全局页）
    func manualCheck() async {
        await performCheck(manual: true)
    }

    /// 「我的」页入口卡出现时的自动检查：5 分钟节流；
    /// 只在空闲/已最新/失败状态触发，发现新版本与下载中不打断。
    func cardAutoCheckIfNeeded() async {
        guard Self.productUpdatesEnabled else { return }
        switch phase {
        case .idle, .upToDate, .failed:
            let now = Date().timeIntervalSince1970
            guard now - lastCardCheckAt >= 300 else { return }
            lastCardCheckAt = now
            await manualCheck()
        default:
            break
        }
    }

    private func performCheck(manual: Bool) async {
        guard Self.productUpdatesEnabled else {
            currentManifest = nil
            offerSheet = false
            phase = .failed("Axilane 独立更新源尚未配置")
            return
        }
        // 下载中不打断；已知新版时手动检查改为重新校验清单
        if case .downloading = phase { return }
        phase = .checking
        var lastFailure = ""
        // auto 模式依次试 GitHub → Gitee；锁定单源时只有一个端点
        for endpoint in Self.endpoints {
            do {
                let manifest = try await Self.fetchLatest(endpoint: endpoint)
                policy.recordSuccess()
                activeSourceLabel = endpoint.label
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
                return
            } catch let error as AppUpdateError {
                lastFailure = error.localizedDescription
            } catch {
                lastFailure = "连接更新源失败：\(error.localizedDescription)"
            }
        }
        policy.recordFailure()
        activeSourceLabel = nil
        phase = .failed(lastFailure.isEmpty ? "所有更新源都不可用" : lastFailure)
    }

    // MARK: Release → 清单

    /// 从单个源端点拉取 latest Release 并解析为清单
    nonisolated private static func fetchLatest(endpoint: UpdateEndpoint) async throws -> AppUpdateManifest {
        var request = URLRequest(url: URL(string: endpoint.apiBase.appending("/releases/latest"))!,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 15)
        request.setValue("Axilane-iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalid("响应异常")
        }
        guard http.statusCode == 200 else {
            throw AppUpdateError.invalid("\(endpoint.label) 返回 \(http.statusCode)")
        }
        guard data.count <= 512 * 1024 else {
            throw AppUpdateError.invalid("版本信息异常")
        }
        return try manifest(fromReleaseJSON: data)
    }

    /// GitHub/Gitee Release JSON → AppUpdateManifest
    nonisolated private static func manifest(fromReleaseJSON data: Data) throws -> AppUpdateManifest {
        try manifest(from: JSONDecoder().decode(GitHubReleasePayload.self, from: data))
    }

    /// GitHub Release → AppUpdateManifest。
    /// 旧版解析器暂保留；缺少 SHA 元数据的 Axilane 清单一律拒绝。
    nonisolated private static func manifest(from payload: GitHubReleasePayload) throws -> AppUpdateManifest {
        let tag = payload.tagName.trimmingCharacters(in: .whitespaces)

        guard tag.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else {
            throw AppUpdateError.invalid("Release tag 格式无法识别（\(tag)）")
        }
        let version = String(tag.dropFirst())
        let body = payload.body ?? ""
        // Build is independent of the three-segment public version.
        guard let metadataRange = body.range(of: #"<!--\s*Axilane build metadata[\s\S]*?-->"#, options: .regularExpression),
              let buildRange = body[metadataRange].range(of: #"(?m)^build:[ \t]*[0-9]+[ \t]*$"#, options: .regularExpression),
              let build = Int(body[metadataRange][buildRange].dropFirst("build:".count).trimmingCharacters(in: .whitespaces)),
              build > 0 else {
            throw AppUpdateError.invalid("Release 缺构建号（\(tag)）")
        }
        guard let asset = payload.assets.first(where: { $0.name == "Axilane-\(version).ipa" }) else {
            throw AppUpdateError.invalid("Release 缺 IPA 附件")
        }

        // SHA256 元数据行（gh_release.py 写入）
        var sha = String(repeating: "0", count: 64)
        if let range = body.range(of: #"SHA256:\s*([0-9a-fA-F]{64})"#,
                                  options: .regularExpression) {
            let hex = body[range].replacingOccurrences(
                of: #"(?i)sha256:\s*"#, with: "", options: .regularExpression)
            let cleaned = hex.trimmingCharacters(in: .whitespaces).lowercased()
            if cleaned.count == 64 { sha = cleaned }
        }
        // Gitee 的 assets 不带 size：从 body 元数据解析（gh_release.py / gitee_release.py 写入）
        var size = asset.size ?? 0
        if size == 0, let range = body.range(of: #"size:\s*(\d+)"#,
                                             options: .regularExpression) {
            let text = body[range].replacingOccurrences(of: "size:", with: "")
                .trimmingCharacters(in: .whitespaces)
            size = Int64(text) ?? 0
        }
        // 展示用 notes：剥掉机器可读元数据注释
        var notes = body
        if let range = notes.range(of: #"<!--\s*Axilane build metadata[\s\S]*?-->"#,
                                   options: .regularExpression) {
            notes.removeSubrange(range)
        }
        notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        let manifest = AppUpdateManifest(
            schemaVersion: 1,
            product: "Axilane",
            version: version,
            build: build,
            minimumOSVersion: "-",
            ipaName: asset.name,
            size: size,
            sha256: sha,
            notes: notes,
            publishedAt: payload.publishedAt,
            assetURL: asset.browserDownloadURL)
        guard manifest.isValid else {
            throw AppUpdateError.invalid("版本信息无效（\(tag)）")
        }
        return manifest
    }

    // MARK: 历史版本

    /// 拉取历史版本（当前首选源最近 15 条；失败静默；每次进入更新页都刷新）
    func loadHistory() async {
        guard let endpoint = Self.endpoints.first else { return }
        var request = URLRequest(url: URL(string: endpoint.apiBase.appending("/releases?per_page=15"))!,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 12)
        request.setValue("Axilane-iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  data.count <= 512 * 1024 else { return }
            let payloads = try JSONDecoder().decode([GitHubReleasePayload].self, from: data)
            history = payloads.compactMap { try? Self.manifest(from: $0) }
                .sorted { $0.build > $1.build }
        } catch {
            // 历史列表拉不到不影响检查/下载，静默即可
        }
    }

    // MARK: 下载

    /// 按当前生效源排优先级的镜像下载列表：同一 tag 在 GitHub/Gitee 两个源都有
    /// 固定路径直链，可由 manifest 直接构造；检查源的附件直链最优先。
    private func mirrorURLs(for manifest: AppUpdateManifest) -> [URL] {
        let tag = "v\(manifest.version)"
        let github = URL(string: "https://github.com/\(Self.githubRepo)/releases/download/\(tag)/\(manifest.ipaName)")
        let gitee = URL(string: "https://gitee.com/\(Self.giteeRepo)/releases/download/\(tag)/\(manifest.ipaName)")
        var urls: [URL] = []
        if let primary = manifest.assetURL.flatMap(URL.init(string:)) {
            urls.append(primary)
        }
        urls += [gitee, github].compactMap { $0 }
        // 首选顺序：检查时生效的源排前，其余镜像兜底；按 URL 去重
        if activeSourceLabel == "GitHub" {
            urls = [github, gitee].compactMap { $0 } + urls
        }
        var seen = Set<String>()
        return urls.filter { seen.insert($0.absoluteString).inserted }
    }

    func startDownload() {
        guard Self.productUpdatesEnabled else {
            phase = .failed("Axilane 独立更新源尚未配置")
            return
        }
        guard case .available(let manifest) = phase, downloadTask == nil else { return }
        pendingManifest = manifest
        phase = .downloading(progress: 0, received: 0, total: manifest.size)
        downloadTask = Task { [weak self] in
            await self?.performDownload(manifest: manifest)
            self?.downloadTask = nil
        }
    }
    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        AppUpdateDownloader.shared.cancel()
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

    /// 镜像下载：按 mirrorURLs 顺序尝试，当前源失败（连不上/校验不符）自动换下一个镜像；
    /// 用户取消则直接回退到可用状态。
    private func performDownload(manifest: AppUpdateManifest) async {
        let mirrors = mirrorURLs(for: manifest)
        var lastError: Error?
        for url in mirrors {
            do {
                let file = try await AppUpdateDownloader.shared.download(url: url) { [weak self] received, total in
                    let expected = total > 0 ? total : manifest.size
                    Task { @MainActor in
                        guard let self, case .downloading = self.phase else { return }
                        self.phase = .downloading(
                            progress: expected > 0 ? min(1, Double(received) / Double(expected)) : 0,
                            received: received,
                            total: expected)
                    }
                }
                let target = try await Task.detached(priority: .utility) {
                    try Self.verifyAndStore(file, manifest: manifest)
                }.value
                phase = .downloaded(fileURL: target, manifest: manifest)
                return
            } catch is CancellationError {
                phase = pendingManifest.map { Phase.available($0) } ?? .idle
                return
            } catch {
                lastError = error
                // 当前镜像失败：继续试下一个镜像
            }
        }
        phase = .failed(lastError?.localizedDescription ?? "所有镜像均下载失败")
    }

    /// 校验：ZIP 头 / 字节数 / SHA-256（Release 无 SHA 元数据时跳过哈希比对），
    /// 通过后落到 Documents/updates
    nonisolated private static func verifyAndStore(_ file: URL,
                                                   manifest: AppUpdateManifest) throws -> URL {
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var digest = SHA256()
        var total: Int64 = 0
        var magicChecked = false
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            if !magicChecked {
                guard chunk.starts(with: [0x50, 0x4B, 0x03, 0x04]) else {
                    throw AppUpdateError.invalid("文件不是有效的 IPA 包")
                }
                magicChecked = true
            }
            digest.update(data: chunk)
            total += Int64(chunk.count)
        }
        guard magicChecked else { throw AppUpdateError.invalid("下载内容为空") }
        guard total == manifest.size else { throw AppUpdateError.sizeMismatch }
        if manifest.hasDigest {
            let actual = digest.finalize().map { String(format: "%02x", $0) }.joined()
            guard actual == manifest.sha256 else { throw AppUpdateError.checksum }
        }
        // 落到 Documents/updates，分享面板与「文件」App 都能取到
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("updates", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent(manifest.ipaName)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: file, to: target)
        return target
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
