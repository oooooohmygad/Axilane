import SwiftUI
import AVKit

/// 记录仪回放页（参考官方「设备文件」）：
/// 文件列表（Qz: /app/getfilelist JSON / Ly: CGI 3015）→ HTTP 直链流播（AVPlayer）+ 删除。
/// 下载直链形如 http://<host>/Novatek/Movie/xxx.mp4（逆向报告第五节）。
struct DashcamFileItem: Identifiable, Hashable {
    let name: String
    let path: String

    var id: String { path }

    var isPhoto: Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")
    }

    @MainActor
    var streamURL: URL? {
        if path.lowercased().hasPrefix("http") { return URL(string: path) }
        let clean = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let host = DashcamStore.shared.host
        guard !host.isEmpty else { return nil }
        return URL(string: "http://\(host)/\(clean)")
    }
}

@MainActor
final class DashcamFilesStore: ObservableObject {
    @Published private(set) var items: [DashcamFileItem] = []
    @Published private(set) var loading = false
    @Published private(set) var message = ""

    private let store = DashcamStore.shared
    /// 媒体文件路径正则：对 XML（Ly 3015）与 JSON（Qz getfilelist）都按子串提取
    private static let mediaPattern = try? NSRegularExpression(
        pattern: "[A-Za-z0-9_\\-./\\\\:]+\\.(?:mp4|mov|ts|jpg|jpeg)",
        options: [.caseInsensitive])

    func load() async {
        loading = true
        message = ""
        defer { loading = false }
        var text = ""
        if store.scheme == "Qz", !store.host.isEmpty {
            // 官方 ready2RemoteFile 序列：停录像 → 进回放模式，列表才有效
            _ = await store.rawPost("/app/setparamvalue?param=rec&value=0")
            _ = await store.rawPost("/app/playback?param=enter")
            // 官方分类：loop=循环录像 event=紧急 emr=碰撞；photo 兜底
            for folder in ["loop", "event", "emr", "photo"] {
                let (ok, body) = await store.rawGet("/app/getfilelist?folder=\(folder)&start=0&end=99999")
                if ok { text += "\n" + body }
            }
            // 官方 leaveRemoteFile：退出回放与录像模式（回直播时 startLive 会重新 enterrecorder）
            _ = await store.rawPost("/app/playback?param=exit")
            _ = await store.rawPost("/app/exitrecorder")
        } else {
            let (res, status) = await store.send(3015)
            text = res.raw
            if !res.ok, res.raw.isEmpty {
                message = "文件列表获取失败（HTTP=\(status)）"
            }
        }
        items = Self.parseItems(from: text)
        if items.isEmpty, message.isEmpty {
            message = store.isConnected ? "未在 SD 卡上找到视频/照片文件" : "未连接记录仪"
        }
    }

    static func parseItems(from text: String) -> [DashcamFileItem] {
        guard let regex = mediaPattern else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, options: [], range: range)
        var seen = Set<String>()
        var results: [DashcamFileItem] = []
        for match in matches {
            guard let matchRange = Range(match.range, in: text) else { continue }
            let raw = String(text[matchRange])
            // 排除 URL 的 host 段（http://192.168.169.1/... 会把 192.168.169.1/ 一起抓进来）
            var path = raw
            if let schemeRange = raw.range(of: "://") {
                path = String(raw[schemeRange.upperBound...])
                if let slash = path.firstIndex(of: "/") { path = String(path[slash...]) }
            }
            path = path.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t\\"))
            let name = path.split(separator: "/").last.map(String.init) ?? path
            guard !name.isEmpty, !seen.contains(path) else { continue }
            seen.insert(path)
            results.append(DashcamFileItem(name: name, path: path))
        }
        // 新文件在前（文件名含日期时间，倒序近似最新优先）
        results.sort { $0.name > $1.name }
        return results
    }

    func delete(_ item: DashcamFileItem) async {
        let ok = await store.deleteFile(item.path)
        if ok {
            items.removeAll { $0.id == item.id }
        }
    }
}

/// 回放列表（参考官方「设备文件」页）
struct DashcamFilesView: View {
    @StateObject private var files = DashcamFilesStore()
    @State private var playingItem: DashcamFileItem?
    @State private var deleteTarget: DashcamFileItem?
    @Environment(\.dismiss) private var dismiss

    private let accent = Color(hex: 0x8B5CF6)

    var body: some View {
        Group {
            if files.items.isEmpty {
                emptyState
            } else {
                fileRows
            }
        }
        .background(Theme.groupedBackground)
        .navigationTitle("设备文件")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("刷新") { Task { await files.load() } }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
                    .disabled(files.loading)
            }
        }
        .task { await files.load() }
        .sheet(item: $playingItem) { item in
            NavigationStack { DashcamPlayerView(item: item) }
        }
        .confirmationDialog(
            "删除 \(deleteTarget?.name ?? "")？",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let target = deleteTarget {
                    Task { await files.delete(target) }
                }
                deleteTarget = nil
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("文件将从记录仪 SD 卡上永久删除")
        }
    }

    private var fileRows: some View {
        List {
            Section {
                ForEach(files.items) { item in
                    Button {
                        playingItem = item
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.isPhoto ? "photo" : "video.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(item.isPhoto ? Theme.brand : accent)
                                .frame(width: 34, height: 34)
                                .background(Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Theme.label)
                                    .lineLimit(1)
                                Text(item.path)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Theme.tertiary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: item.isPhoto ? "arrow.down.circle" : "play.circle")
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deleteTarget = item
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            } footer: {
                Text("点击视频直接流播（边下边播），照片保存到相册；左滑删除 SD 卡文件。删除/格式化属危险操作，请先确认文件已备份。")
            }
        }
        .listStyle(.insetGrouped)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: files.loading ? "arrow.triangle.2.circlepath" : "folder")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(files.loading ? accent : Theme.secondary)
            Text(files.loading ? "正在读取 SD 卡文件列表…" : (files.message.isEmpty ? "暂无文件" : files.message))
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// 流播页：AVPlayer 直连设备 HTTP 直链（IP 字面量不受 ATS 限制）
struct DashcamPlayerView: View {
    let item: DashcamFileItem
    @State private var player: AVPlayer?
    @State private var saveState = ""

    var body: some View {
        VStack(spacing: 12) {
            if item.isPhoto {
                // 照片：直接显示远端图片
                AsyncImage(url: item.streamURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    case .failure:
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 34))
                            .foregroundStyle(Theme.secondary)
                    default:
                        ProgressView("加载中…")
                    }
                }
                .frame(maxHeight: 420)
                .padding(.horizontal, 14)
                Button {
                    savePhoto()
                } label: {
                    Label("保存到相册", systemImage: "square.and.arrow.down")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(.horizontal, 14)
            } else if let player {
                VideoPlayer(player: player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, 14)
            } else {
                Text(item.streamURL?.absoluteString ?? "无效地址")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 14)
            }
            if !saveState.isEmpty {
                Text(saveState)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.brand)
            }
            if !item.isPhoto {
                Text("录像中直接拉取旧文件可能失败或花屏，建议先停止录像再回放")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.horizontal, 14)
            }
            Spacer()
        }
        .padding(.top, 16)
        .background(Theme.groupedBackground)
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let url = item.streamURL, !item.isPhoto {
                let avPlayer = AVPlayer(url: url)
                player = avPlayer
                avPlayer.play()
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    @MainActor
    private func savePhoto() {
        guard let url = item.streamURL else { return }
        saveState = "下载中…"
        Task {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 60
                let (data, _) = try await URLSession.shared.data(for: request)
                guard let image = UIImage(data: data) else {
                    saveState = "下载失败：不是有效图片"
                    return
                }
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                saveState = "已保存到相册"
            } catch {
                saveState = "下载失败：\(error.localizedDescription)"
            }
        }
    }
}
