#if canImport(NinebotDashCore) && AXILANE_NATIVE_TRANSPORT && DEBUG
import SwiftUI
import NinebotDashCore

@MainActor
struct NativeBenchProjectionCard: View {
    @ObservedObject var controller: NativeBenchProjectionController
    @ObservedObject var store: NativeThemeStore
    @AppStorage("axilane.preview.targetIP") private var address = ""
    @AppStorage("axilane.preview.targetFps") private var fps = 0
    @AppStorage("axilane.preview.powerSaving") private var powerSaving = true
    @State private var confirm = false
    @State private var mode: NativeProjectionDataMode = .simulated
    @State private var showLog = false
    private var config: NativeProjectionConfiguration? {
        try? NativeProjectionConfiguration(model: store.model, address: address, fps: fps)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("原生仪表台架测试").font(.headline)
            Text("仅限车辆静止测试。真实数据模式读取手机 GPS 和现有电池设备，不代替原车仪表。")
                .font(.footnote).foregroundStyle(BentoTokens.secondary)
            Picker("数据模式", selection: $mode) {
                ForEach(NativeProjectionDataMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).disabled(controller.phase != .idle)
            Text(controller.status).font(.subheadline.weight(.medium))
            if let stats = controller.stats {
                LabeledContent("连接", value: stats.isConnected ? "已连接" : "等待连接")
                LabeledContent("实际发送帧", value: String(stats.framesSent))
                LabeledContent("实际发送帧率", value: String(format: "%.1f FPS", stats.currentFps))
                LabeledContent("已提交画面", value: String(controller.submittedFrames))
                if let size = controller.resolution { LabeledContent("输出尺寸", value: size) }
            } else if let config {
                Text(config.addressLabel + " · \(config.effectiveFPS) FPS 上限")
                    .font(.caption)
            } else {
                Text("请先在设置中修正投屏参数").font(.caption)
            }
            Button {
                if controller.phase == .idle { confirm = true }
                else { controller.stop() }
            } label: {
                Text(controller.phase == .idle ? "开始台架投屏" :
                     controller.phase == .stopping ? "正在停止…" : "停止投屏")
                    .font(.headline)
                    .foregroundStyle(BentoTokens.coloredInk)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(BentoTokens.accentFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(controller.phase == .stopping ||
                      (controller.phase == .idle && (config == nil || store.activeTheme == nil)))
            Button("投屏诊断日志") { showLog = true }.font(.footnote)
        }
        .padding(BentoTokens.cardInset)
        .background(BentoTokens.surface, in: RoundedRectangle(cornerRadius: BentoTokens.cardRadius))
        .confirmationDialog("确认车辆静止并仅用于台架测试", isPresented: $confirm, titleVisibility: .visible) {
            Button(mode == .simulated ? "确认开始模拟投屏" : "确认读取真实数据") {
                guard let config, let theme = store.activeTheme else { return }
                controller.start(config: config, theme: theme, maxScale: store.maxScaleKmh,
                                 powerSaving: powerSaving, confirmed: true, mode: mode)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("模拟模式不代表实际车速；真实模式须授权定位，GPS 无效或检测到移动将停止。离开仪表、打开设置或切到后台也会停止。")
        }
        .sheet(isPresented: $showLog) {
            NavigationStack {
                ScrollView {
                    Text(controller.log.joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("投屏诊断日志")
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showLog = false }
                } }
            }
        }
    }
}
#endif
