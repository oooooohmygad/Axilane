#if canImport(NinebotDashCore) && POLARIS_NATIVE_TRANSPORT && DEBUG
import SwiftUI
import NinebotDashCore

@MainActor
struct NativeBenchProjectionCard: View {
    @ObservedObject var controller: NativeBenchProjectionController
    @ObservedObject private var ble = DeviceBLEManager.shared
    @Environment(\.activeMainTab) private var activeTab
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var store: NativeThemeStore
    @AppStorage("polaris.preview.targetIP") private var address = ""
    @AppStorage("polaris.preview.targetFps") private var fps = 0
    @AppStorage("polaris.preview.powerSaving") private var powerSaving = true
    @State private var confirm = false
    let simulated: Bool
    private var mode: NativeProjectionDataMode { simulated ? .simulated : .liveGPS }
    private var config: NativeProjectionConfiguration? {
        try? NativeProjectionConfiguration(model: store.model, address: address, fps: fps)
    }

    var body: some View {
        Button {
            if controller.phase == .idle { confirm = true }
            else { controller.stop() }
        } label: {
            Label(controller.phase == .idle ? "开始投屏到\(store.model.displayName)仪表" :
                  controller.phase == .stopping ? "正在停止…" : "停止投屏",
                  systemImage: controller.phase == .idle ? "play.fill" : "stop.fill")
                .font(.headline)
                .foregroundStyle(BentoTokens.coloredInk)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(BentoTokens.accentFill, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(controller.phase == .stopping ||
                  (controller.phase == .idle && (config == nil || store.activeTheme == nil || ble.suniuBusy || ble.suniuScanning)))
        .confirmationDialog("确认车辆静止并仅用于台架测试", isPresented: $confirm, titleVisibility: .visible) {
            Button(mode == .simulated ? "确认开始模拟投屏" : "确认读取真实数据") {
                guard activeTab == .mirror, scenePhase == .active, !ble.suniuBusy, !ble.suniuScanning,
                      ProjectionSessionGate.shared.owner == nil,
                      let config, let theme = store.activeTheme else { return }
                controller.start(config: config, theme: theme, maxScale: store.maxScaleKmh,
                                 powerSaving: powerSaving, confirmed: true, mode: mode)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("模拟模式不代表实际车速；真实模式须授权定位，GPS 无效或检测到移动将停止。离开仪表、打开设置或切到后台也会停止。")
        }
    }
}
#endif
