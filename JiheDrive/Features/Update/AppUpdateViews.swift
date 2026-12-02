import SwiftUI
import UIKit

// MARK: - 设置页入口卡片

struct UpdateEntryCard: View {
    @ObservedObject private var updater = AppUpdateService.shared
    let onOpen: () -> Void

    private var subtitle: String {
        switch updater.phase {
        case .available(let manifest):
            return "发现新版本 · 构建号 \(manifest.build)"
        case .downloading(_, let received, let total):
            return "下载中 \(ByteCountFormatter.string(fromByteCount: received, countStyle: .file))/\(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))"
        case .downloaded:
            return "已下载，待安装"
        case .checking:
            return "正在检查更新…"
        case .failed(let reason):
            return "检查失败：\(reason)"
        case .upToDate:
            return "已是最新版本"
        case .idle:
            return "当前构建号 \(AppUpdateService.installedBuild) · 点按检查"
        }
    }

    private var hasNew: Bool {
        if case .available = updater.phase { return true }
        if case .downloaded = updater.phase { return true }
        return false
    }

    var body: some View {
        AppleCard(padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)) {
            Button {
                onOpen()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: hasNew ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath.circle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(hasNew ? Theme.green : Theme.brand)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("版本更新")
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.label)
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(hasNew ? Theme.green : Theme.secondary)
                    }
                    Spacer(minLength: 4)
                    if hasNew {
                        Text("NEW")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.green))
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                .contentShape(Rectangle())
            }
                .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
        }
        // 进入「我的」页自动检查一次（5 分钟节流；发现新版本/下载中不打断）
        .task { await updater.cardAutoCheckIfNeeded() }
    }
}

// MARK: - 更新页（设置页/全局弹窗共用）

/// GitHub 发布时间是 ISO8601（如 2026-12-01T13:37:59Z），裸显很难看；
/// 转本地时区「yyyy-MM-dd HH:mm」，解析不了就原样返回（兼容旧格式）。
func prettyReleaseDate(_ raw: String) -> String {
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime]
    if let date = parser.date(from: raw) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
    return raw
}

/// 更新说明排版：把服务器清单里的纯文本渲染成「标题 / 圆点列表 / 提示块」，
/// 而不是一整团带换行的正文。服务器 notes 约定：
/// `·` 或 `-` 开头 = 条目；`提示`/`注意` 开头 = 提示块；`…：` 结尾 = 小标题。
struct UpdateNotesView: View {
    let notes: String
    var fontSize: CGFloat = 14
    /// 历史版本列表用紧凑模式：只放前 4 段
    var compact: Bool = false

    private enum Block {
        case title(String)
        case bullet(String)
        case hint(String)
        case body(String)
    }

    private var allBlocks: [Block] {
        notes
            .split(separator: "\n", omittingEmptySubsequences: false)
            .compactMap { raw -> Block? in
                let line = raw.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty else { return nil }
                if let first = line.first, "·•-*".contains(first) {
                    let text = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                    return text.isEmpty ? nil : .bullet(text)
                }
                if line.hasPrefix("提示") || line.hasPrefix("注意") {
                    return .hint(line)
                }
                if line.hasSuffix("：") || line.hasSuffix(":") {
                    return .title(line)
                }
                return .body(line)
            }
    }

    private var blocks: [Block] {
        compact ? Array(allBlocks.prefix(4)) : allBlocks
    }

    var body: some View {
        let items = blocks
        let truncated = allBlocks.count > items.count
        VStack(alignment: .leading, spacing: compact ? 4 : 7) {
            ForEach(items.indices, id: \.self) { index in
                row(items[index], isFirst: index == 0)
            }
            if truncated {
                Text("更多见更新页")
                    .font(.system(size: max(fontSize - 2, 10)))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.top, 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ block: Block, isFirst: Bool) -> some View {
        switch block {
        case .title(let text):
            Text(text)
                .font(.system(size: fontSize + 0.5, weight: .semibold))
                .foregroundStyle(Theme.label)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, isFirst ? 0 : 4)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Circle()
                    .fill(Theme.brand.opacity(0.65))
                    .frame(width: 4.5, height: 4.5)
                    .offset(y: -fontSize * 0.28)
                Text(text)
                    .font(.system(size: fontSize))
                    .foregroundStyle(Theme.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 2)
        case .hint(let text):
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: fontSize - 1.5))
                    .foregroundStyle(Theme.orange)
                    .offset(y: 1)
                Text(text)
                    .font(.system(size: fontSize - 0.5))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.orange.opacity(0.09))
            )
            .padding(.top, 2)
        case .body(let text):
            Text(text)
                .font(.system(size: fontSize))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct UpdateSheet: View {
    @ObservedObject private var updater = AppUpdateService.shared
    /// 自动弹出的更新页带「稍后再说 / 忽略此版本」
    var automatic = false
    var close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var sharing = false
    @State private var exporting = false
    /// 按下按钮瞬间捕获的文件 URL。sheet 内容绝不能对会变的 phase 做模式匹配：
    /// 后台自动检查（卡片 5 分钟节流/手动重检）会把 phase 切到 .checking/.available，
    /// `if case .downloaded` 不成立 → sheet 弹出空内容 = 白屏（用户实测复现）
    @State private var shareURL: URL?
    @State private var exportURL: URL?
    @State private var fileMissingHint = false
    @State private var showServerEditor = false
    @State private var serverURL = AppUpdateService.serverBaseURL

    /// 清单在检查到新版后全程保留（下载/下载完成阶段也展示版本信息）
    private var manifest: AppUpdateManifest? { updater.currentManifest }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    statusHeader
                        .onLongPressGesture(minimumDuration: 0.6) {
                            // 隐藏入口：长按状态区才能改服务器地址（日常不显示）
                            showServerEditor = true
                            serverURL = AppUpdateService.serverBaseURL
                        }
                    if let manifest { notesSection(manifest) }
                    actionSection
                    historySection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.groupedBackground)
            .navigationTitle(automatic ? "版本更新" : "检查更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        if automatic { AppUpdatePolicy().snooze() }
                        if let close { close() } else { dismiss() }
                    }
                }
            }
            .task { await updater.loadHistory() }
        }
        .sheet(isPresented: $sharing) {
            if let shareURL { ActivityShareSheet(items: [shareURL]) }
        }
        .sheet(isPresented: $exporting) {
            if let exportURL { DocumentExportSheet(url: exportURL) }
        }
    }

    private var statusHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            statusLabel
            // 对外版本号 v1.x 由 ship.py 每次发版自动递增，与构建号一一对应
            Text("当前安装 v\(AppUpdateService.installedVersion)（构建号 \(AppUpdateService.installedBuild)）")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
            if let manifest {
                Text("最新版本 v\(manifest.version)（构建号 \(manifest.build)）· \(ByteCountFormatter.string(fromByteCount: manifest.size, countStyle: .file))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hasNew ? Theme.green : Theme.secondary)
            }
            if let date = manifest?.publishedAt, !date.isEmpty {
                Text("发布时间：\(prettyReleaseDate(date))")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    private var hasNew: Bool {
        switch updater.phase {
        case .available, .downloading, .downloaded: return true
        default: return false
        }
    }

    private var statusLabel: some View {
        Group {
            switch updater.phase {
            case .idle:
                Label("点下方按钮检查更新", systemImage: "info.circle")
            case .checking:
                Label("正在检查更新…", systemImage: "hourglass")
            case .upToDate(let local, let remote):
                Label(local >= remote ? "已是最新版本" : "清单版本异常", systemImage: "checkmark.seal.fill")
            case .available(let manifest):
                Label(manifest.build > AppUpdateService.installedBuild ? "发现新版本" : "版本信息",
                      systemImage: "arrow.down.circle.fill")
            case .downloading(let progress, _, _):
                Label("正在下载 \(Int(progress * 100))%", systemImage: "arrow.down.circle")
            case .downloaded:
                Label("下载完成 · 校验通过", systemImage: "checkmark.circle.fill")
            case .failed:
                Label("检查失败", systemImage: "exclamationmark.triangle.fill")
            }
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(updater.phase.isFailure ? Theme.orange : Theme.brand)
    }

    @ViewBuilder
    private func notesSection(_ manifest: AppUpdateManifest) -> some View {
        AppleCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.brand)
                    Text("更新说明")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                    Spacer(minLength: 0)
                }
                UpdateNotesView(notes: manifest.notes, fontSize: 14)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        VStack(spacing: 10) {
            switch updater.phase {
            case .idle, .upToDate:
                Button { Task { await updater.manualCheck() } } label: {
                    Label("检查更新", systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(UpdatePrimaryStyle())
            case .checking:
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            case .available(let manifest):
                Button { updater.startDownload() } label: {
                    Label("下载更新 · \(ByteCountFormatter.string(fromByteCount: manifest.size, countStyle: .file))",
                          systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(UpdatePrimaryStyle())
                // 服务器随时可能再发新版：发现新版本状态下也要能重新检测
                Button { Task { await updater.manualCheck() } } label: {
                    Label("重新检测", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(UpdateSecondaryStyle())
            case .downloading(let progress, _, _):
                VStack(spacing: 8) {
                    ProgressView(value: progress)
                    Text("\(ByteCountFormatter.string(fromByteCount: Int64(Double(progress) * Double(currentSize)), countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: currentSize, countStyle: .file))")
                        .font(.system(size: 12, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.vertical, 6)
                Button("取消下载", role: .cancel) { updater.cancelDownload() }
                    .buttonStyle(UpdateSecondaryStyle())
            case .downloaded(let fileURL, _):
                Button {
                    guard FileManager.default.fileExists(atPath: fileURL.path) else {
                        fileMissingHint = true
                        return
                    }
                    shareURL = fileURL
                    sharing = true
                } label: {
                    Label("打开或分享 IPA", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(UpdatePrimaryStyle())
                Button {
                    guard FileManager.default.fileExists(atPath: fileURL.path) else {
                        fileMissingHint = true
                        return
                    }
                    fileMissingHint = false
                    exportURL = fileURL
                    exporting = true
                } label: {
                    Label("保存到文件", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(UpdateSecondaryStyle())
                if fileMissingHint {
                    // 下载件落在 tmp/，系统随时可能清理；没了就别弹空白 sheet，明说原因
                    Text("下载文件已被系统清理，点「重新检测」重新下载即可。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                // 已下载状态下服务器又发了新版：重新检测后按新构建号重新下载
                Button { Task { await updater.manualCheck() } } label: {
                    Label("重新检测", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(UpdateSecondaryStyle())
                Text("IPA 未签名，请分享给签名工具（爱思助手/SideStore 等）签名安装。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            case .failed(let reason):
                Text(reason)
                    .font(.system(size: 13))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { Task { await updater.manualCheck() } } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(UpdatePrimaryStyle())
            }
            if automatic {
                Button("下次再说") {
                    AppUpdatePolicy().snooze()
                    finish()
                }
                .buttonStyle(UpdateSecondaryStyle())
                Button("此版本不再提醒") {
                    if let build = manifest?.build { AppUpdatePolicy().ignore(build: build) }
                    finish()
                }
                .buttonStyle(UpdateSecondaryStyle())
            }
        }
    }

    private var currentSize: Int64 {
        switch updater.phase {
        case .downloading(_, _, let total): return max(1, total)
        case .available(let m): return m.size
        default: return 1
        }
    }

    /// 历史版本与更新内容（服务器 history.json；拉不到时整段不显示）
    @ViewBuilder
    private var historySection: some View {
        if !updater.history.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("历史版本")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                AppleCard(padding: EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14)) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(updater.history, id: \.build) { entry in
                            historyRow(entry)
                            if entry.build != updater.history.last?.build {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func historyRow(_ entry: AppUpdateManifest) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("v\(entry.version)")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.label)
                Text("构建号 \(entry.build)")
                    .font(.system(size: 12, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
                if entry.build == AppUpdateService.installedBuild {
                    Text("当前")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.brand)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.brand.opacity(0.12)))
                }
                if entry.build == manifest?.build {
                    Text("最新")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.green))
                }
                Spacer(minLength: 0)
                if let date = entry.publishedAt, !date.isEmpty {
                    Text(prettyReleaseDate(date))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            UpdateNotesView(notes: entry.notes, fontSize: 12.5, compact: true)
                .textSelection(.enabled)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                showServerEditor.toggle()
                serverURL = AppUpdateService.serverBaseURL
            } label: {
                HStack {
                    Text("更新源（GitHub Releases API 根）")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    Image(systemName: showServerEditor ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showServerEditor {
                TextField("https://api.github.com/repos/用户/仓库", text: $serverURL)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(.system(size: 13, design: .monospaced))
                Button("保存地址并重新检查") {
                    AppUpdateService.serverBaseURL = serverURL
                    Task { await updater.manualCheck() }
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.brand)
            }
        }
        .padding(.top, 6)
    }

    private func finish() {
        if let close { close() } else { dismiss() }
    }
}

extension AppUpdateService.Phase {
    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}

// MARK: - 按钮样式

struct UpdatePrimaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.brand.opacity(configuration.isPressed ? 0.8 : 1)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct UpdateSecondaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.brand)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.brand.opacity(0.1)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

// MARK: - 分享 / 导出

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = controller.view
        controller.popoverPresentationController?.sourceRect = controller.view.bounds
        controller.popoverPresentationController?.permittedArrowDirections = []
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct DocumentExportSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // 下载件在 tmp/：既可能被系统清理，部分系统版本上从 tmp 导出会得到空白选择器。
        // 先拷到 Documents（文件 App「我的 iPhone/JiheDrive」里也可见），拷贝失败才退回原地址。
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let target = docs.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: target)
        if (try? FileManager.default.copyItem(at: url, to: target)) != nil {
            return UIDocumentPickerViewController(forExporting: [target], asCopy: true)
        }
        return UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
