import SwiftUI

/// 记录仪设置页（参考官方设置布局）：
/// Qz 方案：/app/getparamvalue?param=all 动态读取 + /app/setparamvalue 写回；
/// Ly 方案：CGI 命令写入（2008 水印 / 2003 循环时长 / 2002 分辨率 / 2011 碰撞感应），
/// Ly 无统一回读接口，当前值用本地记忆展示。
/// 危险操作（格式化 / 恢复出厂）带二次确认。
@MainActor
final class DashcamSettingsStore: ObservableObject {
    struct ParamRow: Identifiable {
        let key: String
        let label: String
        var value: String
        var id: String { key }
        /// 只有已知布尔键才渲染成开关，避免 rec_resolution 这类 0/1 数值误判
        var isBool: Bool { Self.boolKeys.contains(key) && (value == "0" || value == "1") }
        static let boolKeys: Set<String> = ["watermark", "audio", "mic", "wdr", "logo"]
    }

    @Published private(set) var rows: [ParamRow] = []
    @Published private(set) var loading = false
    @Published private(set) var message = ""

    /// 外部视图设置成功后的提示（message 对外只读，统一走这里）
    func setMessage(_ text: String) { message = text }

    /// Ly 方案本地记忆的设置值（key → 显示值）
    @Published private(set) var lyValues: [String: String] = [:]

    private let store = DashcamStore.shared
    private static let lyDefaultsKey = "dashcam.ly.settings"

    /// 已知参数的中文显示名（其余键原样显示）
    static let knownLabels: [(key: String, label: String)] = [
        ("watermark", "视频水印"),
        ("record_time", "循环录像时间"),
        ("cycletime", "循环录像时间"),
        ("loop_time", "循环录像时间"),
        ("rec_time", "循环录像时间"),
        ("rec_duration", "循环录像时间"),
        ("quality", "录像质量"),
        ("resolution", "录像质量"),
        ("video_resolution", "录像质量"),
        ("rec_resolution", "录像质量"),
        ("gsensor", "碰撞感应"),
        ("g_sensor", "碰撞感应"),
        ("gsensor_level", "碰撞感应"),
        ("audio", "录音"),
        ("mic", "麦克风"),
        ("wdr", "宽动态 WDR"),
        ("switchcam", "前后摄像头"),
        ("language", "语言"),
        ("time_zone", "时区"),
        ("wifi_passwd", "WiFi 密码"),
        ("ssid", "设备名称"),
    ]

    init() {
        lyValues = UserDefaults.standard.dictionary(forKey: Self.lyDefaultsKey) as? [String: String] ?? [:]
    }

    var isQz: Bool { store.scheme == "Qz" }

    func load() async {
        loading = true
        message = ""
        defer { loading = false }
        if isQz {
            let (ok, text) = await store.rawGet("/app/getparamvalue?param=all")
            guard ok, let data = text.data(using: .utf8),
                  var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                message = ok ? "参数接口返回格式异常" : "参数读取失败：\(text)"
                if rows.isEmpty { rows = [] }
                return
            }
            // Qz 响应外层是 {"result":0,"info":{…真参数…}}：
            // 拆掉 result，展开 info 当参数表（之前没拆包，info/result 被当成参数显示了）
            if let info = object["info"] as? [String: Any] { object = info }
            object.removeValue(forKey: "result")
            var result: [ParamRow] = []
            // 已知键排前，显示中文
            for (key, label) in Self.knownLabels {
                if let value = object[key] {
                    result.append(ParamRow(key: key, label: label, value: "\(value)"))
                }
            }
            for key in object.keys.sorted() where !Self.knownLabels.contains(where: { $0.key == key }) {
                let value = object[key]
                result.append(ParamRow(key: key, label: key, value: "\(value ?? "null")"))
            }
            rows = result
        } else {
            // Ly：无回读，展示本地记忆 + 常用预设
            var result: [ParamRow] = []
            for preset in Self.lyPresets {
                let value = lyValues[preset.key] ?? preset.defaultValue
                result.append(ParamRow(key: preset.key, label: preset.label, value: value))
            }
            rows = result
        }
    }

    func set(key: String, value: String) async -> Bool {
        if isQz {
            let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
            let (ok, text) = await store.rawPost("/app/setparamvalue?param=\(key)&value=\(encoded)")
            if !ok { message = "设置失败：\(text)" }
            return ok
        }
        // Ly：按 key 映射 CGI 命令
        guard let preset = Self.lyPresets.first(where: { $0.key == key }) else { return false }
        guard let par = UInt8(value.trimmingCharacters(in: .whitespaces)) else {
            message = "参数需为数字（\(preset.hint)）"
            return false
        }
        let (res, _) = await store.send(preset.cmd, par: Int(par))
        guard res.ok else {
            message = "设置失败（\(res.status)）"
            return false
        }
        lyValues[key] = value
        UserDefaults.standard.set(lyValues, forKey: Self.lyDefaultsKey)
        if let index = rows.firstIndex(where: { $0.key == key }) {
            rows[index].value = value
        }
        return true
    }

    func setWiFiPassword(_ password: String) async -> Bool {
        if isQz {
            return await set(key: "wifi_passwd", value: password)
        }
        let (res, _) = await store.send(3004, str: password)
        if !res.ok { message = "WiFi 密码修改失败（\(res.status)）" }
        return res.ok
    }

    // MARK: Ly 预设（par 值按 Novatek 通用惯例，个别固件档位可能不同）

    struct LyPreset {
        let key: String, label: String, cmd: Int, defaultValue: String, hint: String
    }

    static let lyPresets: [LyPreset] = [
        LyPreset(key: "watermark", label: "视频水印", cmd: 2008, defaultValue: "1", hint: "0=关 1=开"),
        LyPreset(key: "record_time", label: "循环录像时间", cmd: 2003, defaultValue: "0", hint: "0=1分钟 1=2分钟 2=3分钟 3=5分钟（常见映射）"),
        LyPreset(key: "quality", label: "录像质量", cmd: 2002, defaultValue: "0", hint: "数值见固件档位，一般 0 为最高"),
        LyPreset(key: "gsensor", label: "碰撞感应", cmd: 2011, defaultValue: "2", hint: "0=关 1=低 2=中 3=高"),
    ]
}

/// 设置页（布局参考官方：名称/密码卡、参数卡、存储与版本卡、格式化/恢复出厂）
struct DashcamSettingsView: View {
    @StateObject private var settings = DashcamSettingsStore()
    @State private var editingRow: DashcamSettingsStore.ParamRow?
    @State private var editorText = ""
    @State private var showFormatConfirm = false
    @State private var showResetConfirm = false
    @State private var showPasswordEditor = false
    @State private var passwordText = ""
    @State private var busy = false

    private let accent = Color(hex: 0x8B5CF6)
    private var store: DashcamStore { DashcamStore.shared }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                nameCard
                if !settings.rows.isEmpty {
                    paramCard
                }
                infoCard
                if !settings.message.isEmpty {
                    Text(settings.message)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                formatButton
                resetButton
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 40)
        }
        .background(Theme.groupedBackground)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .task { await settings.load() }
        .sheet(item: $editingRow) { row in
            paramEditor(row: row)
        }
        .confirmationDialog("格式化 SD 卡？", isPresented: $showFormatConfirm, titleVisibility: .visible) {
            Button("格式化", role: .destructive) {
                Task {
                    busy = true
                    _ = await store.formatSDCard()
                    busy = false
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("卡上所有录像和照片将被清除，操作不可恢复")
        }
        .confirmationDialog("恢复出厂设置？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("恢复出厂", role: .destructive) {
                Task {
                    busy = true
                    _ = await store.factoryReset()
                    busy = false
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("所有设置将重置，设备会重启，WiFi 配置可能改变导致断连")
        }
        .alert("修改 WiFi 密码", isPresented: $showPasswordEditor) {
            TextField("新密码", text: $passwordText)
            Button("保存") {
                let value = passwordText.trimmingCharacters(in: .whitespaces)
                guard !value.isEmpty else { return }
                Task {
                    busy = true
                    let ok = await settings.setWiFiPassword(value)
                    busy = false
                    if ok { settings.setMessage("WiFi 密码已修改，之后重连热点用新密码") }
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - 卡片

    private var nameCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("设备名称 / 密码")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.label)
                HStack {
                    Text(store.ssid ?? store.host)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.label)
                    Spacer()
                }
                Divider()
                Button {
                    passwordText = ""
                    showPasswordEditor = true
                } label: {
                    HStack {
                        Text("WiFi 密码")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.label)
                        Spacer()
                        Text("修改")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                }
                .disabled(busy || !store.isConnected)
            }
        }
    }

    private var paramCard: some View {
        AppleCard(padding: 6) {
            VStack(spacing: 0) {
                ForEach(settings.rows) { row in
                    rowView(row: row)
                    if row.key != settings.rows.last?.key {
                        Divider().padding(.leading, 14)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func rowView(row: DashcamSettingsStore.ParamRow) -> some View {
        if row.isBool {
            HStack {
                Text(row.label)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.label)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { row.value == "1" },
                    set: { newValue in
                        Task {
                            busy = true
                            let ok = await settings.set(key: row.key, value: newValue ? "1" : "0")
                            busy = false
                            if ok { settings.setMessage("\(row.label) 已设置") }
                        }
                    }))
                    .labelsHidden()
                    .tint(accent)
                    .disabled(busy)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        } else {
            Button {
                editorText = row.value
                editingRow = row
            } label: {
                HStack {
                    Text(row.label)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.label)
                    Spacer()
                    Text(row.value)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
        }
    }

    private var infoCard: some View {
        AppleCard(padding: 6) {
            VStack(spacing: 0) {
                infoRow(label: "存储空间", value: store.sdFreeText ?? "--")
                Divider().padding(.leading, 14)
                infoRow(label: "设备版本信息", value: store.firmware ?? "--")
                Divider().padding(.leading, 14)
                infoRow(label: "电量", value: store.battery.map { "\($0)%" } ?? "--")
            }
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(Theme.label)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var formatButton: some View {
        Button {
            showFormatConfirm = true
        } label: {
            Text("SD 卡格式化")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .disabled(busy || !store.isConnected)
    }

    private var resetButton: some View {
        Button {
            showResetConfirm = true
        } label: {
            Text("恢复出厂设置")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.label)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .disabled(busy || !store.isConnected)
    }

    // MARK: - 参数编辑

    private func paramEditor(row: DashcamSettingsStore.ParamRow) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(row.label)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.label)
                TextField("参数值", text: $editorText)
                    .font(.system(size: 15, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !settings.isQz {
                    let preset = DashcamSettingsStore.lyPresets.first(where: { $0.key == row.key })
                    if let hint = preset?.hint {
                        Text("取值参考：\(hint)")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                Text("键名：\(row.key)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.tertiary)
                Button {
                    let value = editorText.trimmingCharacters(in: .whitespaces)
                    guard !value.isEmpty else { return }
                    Task {
                        busy = true
                        let ok = await settings.set(key: row.key, value: value)
                        busy = false
                        if ok {
                            settings.setMessage("\(row.label) 已设置为 \(value)")
                            editingRow = nil
                        }
                    }
                } label: {
                    Text(busy ? "保存中…" : "保存")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(busy)
                Spacer()
            }
            .padding(16)
            .background(Theme.groupedBackground)
            .navigationTitle("编辑参数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { editingRow = nil }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
