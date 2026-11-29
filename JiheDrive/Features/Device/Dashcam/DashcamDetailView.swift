import SwiftUI
import UIKit

/// 极核记录仪（实验）详情页：WiFi 直连 Novatek 方案设备。
/// 实时画面（RTSP → VideoToolbox）+ 拍照 / 录像控制 / 截图保存 + 状态轮询 + 通信日志。
/// 协议来自 idGoLive 逆向（HTTP CGI 命令表 + SDP 参数集拉流）。
struct DashcamDetailView: View {
    @ObservedObject var store: DashcamStore
    @State private var ssidField = ""
    @State private var passwordField = ""
    @State private var joining = false
    @State private var joinMessage = ""
    @State private var saveResult = ""

    private let accent = Color(hex: 0x8B5CF6)
    private var connected: Bool { store.isConnected }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 8) {
                headerRow
                if !connected {
                    wifiCard
                }
                liveCard
                controlCard
                statusCard
                logCard
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 48)
        }
        .background(Theme.groupedBackground)
        .navigationTitle("记录仪（实验）")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if ssidField.isEmpty {
                ssidField = store.savedSSID
                passwordField = store.savedPassword
            }
            switch store.phase {
            case .idle, .failed:
                store.connect()
            default:
                break
            }
        }
        .onDisappear {
            // 离开页面停拉流省电，连接与轮询保留
            store.stopLive()
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.host.isEmpty ? "未连接" : store.host)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.label)
                Text(store.scheme.isEmpty ? "Novatek 方案 · WiFi 直连" : "\(store.scheme) 方案 · WiFi 直连")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 8)
            StatusPill(
                text: store.phase == .probing ? "连接中"
                    : (connected ? "已连接" : (store.phase == .idle ? "未连接" : "失败")),
                color: connected ? Theme.green : (store.phase == .probing ? Theme.brand : Theme.secondary),
                pulsing: connected || store.phase == .probing
            )
        }
    }

    // MARK: - 一键连接（未连接时显示）

    private var wifiCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("一键连接记录仪热点")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer()
                    if !store.savedSSID.isEmpty {
                        Button("忘记配置") {
                            store.forgetWiFi()
                            ssidField = ""
                            passwordField = ""
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.red)
                    }
                }
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 20)
                        TextField("热点名称（如 ZEEHO-xxxx / 192.168.1.254 网段）", text: $ssidField)
                            .font(.system(size: 13))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Divider()
                    HStack(spacing: 8) {
                        Image(systemName: "key")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 20)
                        SecureField("热点密码（机器贴纸/说明书上）", text: $passwordField)
                            .font(.system(size: 13))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }
                .padding(10)
                .background(Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                actionButton(
                    title: joining ? "正在连接…" : "一键连接",
                    icon: "wifi.router",
                    tint: accent,
                    enabled: !joining
                ) {
                    joinWiFi()
                }
                if !joinMessage.isEmpty {
                    Text(joinMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.orange)
                }
                Label("系统会弹出「加入网络」确认框，点加入即可；连上记录仪后蜂窝数据照常可用，原 WiFi 会被顶掉。热点信息也可从投屏页扫码自动回填。",
                      systemImage: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func joinWiFi() {
        joining = true
        joinMessage = ""
        Task {
            let error = await store.joinWiFi(ssid: ssidField, password: passwordField)
            joining = false
            if let error {
                joinMessage = error
            }
        }
    }

    // MARK: - 实时画面

    private var liveCard: some View {
        AppleCard(padding: 10) {
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black)
                        .aspectRatio(16 / 9, contentMode: .fit)
                    if store.liveActive {
                        DashcamLiveView(decoder: store.decoder, isLive: store.liveActive)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: connected ? "video.slash" : "wifi.slash")
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                            Text(connected ? "画面未开启" : "未连接记录仪")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    if store.liveActive {
                        VStack {
                            HStack {
                                Spacer()
                                Text("实时 \(String(format: "%.0f", store.liveFPS)) fps")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.45), in: Capsule())
                                    .padding(8)
                            }
                            Spacer()
                        }
                    }
                }

                if case .failed(let reason) = store.phase {
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !saveResult.isEmpty {
                    Text(saveResult)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.brand)
                }

                HStack(spacing: 10) {
                    actionButton(
                        title: store.liveActive ? "停止画面" : "开始画面",
                        icon: store.liveActive ? "stop.fill" : "play.fill",
                        tint: store.liveActive ? Theme.red : accent,
                        enabled: connected
                    ) {
                        if store.liveActive {
                            store.stopLive()
                        } else {
                            store.startLive()
                        }
                    }
                    actionButton(
                        title: "保存截图",
                        icon: "square.and.arrow.down",
                        tint: Theme.brand,
                        enabled: store.decoder.snapshot() != nil
                    ) {
                        saveSnapshot()
                    }
                }
            }
        }
    }

    // MARK: - 控制

    private var controlCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("控制")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.label)
                HStack(spacing: 10) {
                    actionButton(
                        title: "拍照",
                        icon: "camera.fill",
                        tint: Theme.green,
                        enabled: connected
                    ) {
                        store.capture()
                    }
                    actionButton(
                        title: store.recording ? "停止录像" : "开始录像",
                        icon: store.recording ? "stop.circle.fill" : "record.circle",
                        tint: store.recording ? Theme.red : Theme.orange,
                        enabled: connected
                    ) {
                        store.toggleRecord()
                    }
                }
                HStack(spacing: 8) {
                    Label("拍照 / 录像文件保存在记录仪 SD 卡，可经设备自带 WiFi 下载", systemImage: "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
    }

    // MARK: - 状态

    private var statusCard: some View {
        AppleCard(padding: 14) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    tile(value: batteryText, unit: "%", label: "电量", color: Theme.green)
                    tile(value: store.recording ? "录像中" : "待机", unit: "", label: "状态",
                         color: store.recording ? Theme.red : Theme.secondary)
                    tile(value: recordTimeText, unit: "", label: "已录时长", color: Theme.orange)
                }
                HStack(spacing: 8) {
                    tile(value: store.sdFreeText ?? "--", unit: "", label: "SD 剩余", color: Theme.brand)
                    tile(value: store.ssid ?? "--", unit: "", label: "设备 SSID", color: accent)
                    tile(value: store.firmware ?? "--", unit: "", label: "固件", color: Theme.secondary)
                }
            }
        }
    }

    private var batteryText: String {
        if let battery = store.battery { return "\(battery)" }
        return "--"
    }

    private var recordTimeText: String {
        guard let seconds = store.recordSeconds else { return "--" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - 日志

    private var logCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("通信日志")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer()
                    if !store.logs.isEmpty {
                        Button("复制") {
                            UIPasteboard.general.string = store.logs.joined(separator: "\n")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                    }
                }
                if store.logs.isEmpty {
                    Text("暂无记录")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiary)
                } else {
                    ForEach(store.logs.prefix(30).indices, id: \.self) { index in
                        Text(store.logs[index])
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    // MARK: - 组件

    private func actionButton(title: String, icon: String, tint: Color, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 14, weight: .bold))
            }
            .foregroundStyle(enabled ? Color.white : Theme.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(enabled ? tint : Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.95, brightness: 0))
        .disabled(!enabled)
    }

    private func tile(value: String, unit: String, label: String, color: Color) -> some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                }
            }
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 截图保存

    private func saveSnapshot() {
        guard let image = store.snapshotJPEG() else {
            saveResult = "暂无画面可保存"
            clearSaveResultLater()
            return
        }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        saveResult = "已保存到相册"
        clearSaveResultLater()
    }

    private func clearSaveResultLater() {
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            saveResult = ""
        }
    }
}
