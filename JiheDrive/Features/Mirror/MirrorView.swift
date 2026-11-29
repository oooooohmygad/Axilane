import SwiftUI
import WebKit

/// CarPlay 页：CarWithin 式单页流程——预览即操作面（点按/滑动直接控制），
/// 启动立即进进度（自检是第 0 步），Wi-Fi 与输出设置内联成卡片，无流程弹窗。
struct MirrorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = MirrorStore()
    @StateObject private var controller = CPMirrorController()
    @ObservedObject private var bmsStore = BMSStore.shared
    @ObservedObject private var ble = DeviceBLEManager.shared

    @State private var checks: [CPMirrorDiagnostics.CheckResult] = []
    @State private var runningChecks = false
    /// 自检硬性失败的合并原因（内联展示，不再弹窗）
    @State private var checkFailure: String?
    @State private var showExport = false
    @State private var exportURL: URL?
    @State private var showFullscreen = false
    @State private var wifiSaveTask: Task<Void, Never>?
    @State private var wifiSaved = false
    @State private var showLogs = false
    @State private var showSettings = false
    @State private var showQRScan = false
    /// 分辨率/帧率/图标大小属「重启 CarPlay 生效」参数：改动后亮出提示，关弹窗复位
    @State private var displayNeedsRestart = false
    @State private var showStartupHint = false
    @State private var startupHintTask: Task<Void, Never>?
    @State private var exitButtonVisible = true
    @State private var exitFadeTask: Task<Void, Never>?
    @State private var showVehicleInfo = false
    /// 全屏是否横屏（用户点旋转按钮自选，不自动翻转）
    @State private var fullscreenLandscape = false
    /// 氛围光联动（写穿到 BMSOverlayConfig 持久化）
    @State private var ambientGlowMode = BMSOverlayConfig.glowMode
    @State private var ambientGlowMax = BMSOverlayConfig.glowMaxValue
    /// 氛围光实时颜色（保护板功率/电流 → 绿→橙→红）
    private var ambientGlowColor: Color? {
        guard ambientGlowMode != .off else { return nil }
        guard ble.isConnected(.bms), let realtime = bmsStore.realtime else { return nil }
        let value: Double
        if ambientGlowMode == .power {
            value = Double(abs(realtime.power))
        } else {
            value = abs(realtime.current)
        }
        return Self.ambientHeatColor(value: value, maxV: ambientGlowMax)
    }

    /// 负载比例 → 色（0→绿，0.5→橙，1→红）；拆成静态方法降低表达式复杂度
    private static func ambientHeatColor(value: Double, maxV: Double) -> Color {
        let ratio = min(1.0, max(0.0, value / max(1.0, maxV)))
        let hue = 0.33 * (1.0 - ratio)
        return Color(hue: hue, saturation: 0.92, brightness: 1.0)
    }

    // BMS 叠画（本地状态驱动 UI；写入 UserDefaults 持久化）
    @State private var bmsOverlayEnabled = BMSOverlayConfig.enabled
    @State private var bmsOverlayPosition = BMSOverlayConfig.position
    @State private var bmsOverlaySize = BMSOverlayConfig.size
    @State private var bmsOverlayFields = BMSOverlayConfig.fields

    var body: some View {
        // 生命周期修饰链拆出 body（表达式过大导致编译器类型检查超时）
        withLifecycleModifiers(
            mainScrollView
                .background(Theme.groupedBackground)
        )
    }

    /// 页面主体（标题 + 预览 + 启动卡）
    private var mainScrollView: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                LargeTitle(
                    "CarPlay",
                    subtitle: bodySubtitle
                ) {
                    HStack(spacing: 10) {
                        circleIcon("gearshape.fill", label: "CarPlay 设置") { showSettings = true }
                        circleIcon("doc.text.magnifyingglass", label: "运行日志") { showLogs = true }
                    }
                }
                .staggerIn(0)

                previewSection.staggerIn(1)

                launchCard.staggerIn(2)
            }
            .padding(.horizontal, Theme.page)
            .padding(.top, 8)
            .padding(.bottom, 118)
        }
    }

    private var bodySubtitle: String {
        if controller.hasVideo {
            return "画面已就绪 · 点画面进全屏操作，直接点按/滑动"
        }
        return "启动后画面在上方，点画面进全屏直接操作"
    }

    /// onAppear / onChange / sheet / 全屏 cover 等生命周期修饰（从 body 拆出）
    private func withLifecycleModifiers(_ view: some View) -> some View {
        view
            .onAppear {
                // 只做本地检查；蓝牙/定位/本地网络权限一律延迟到真正需要时
                store.recheckIdentity()
                refreshBMSOverlayBurnIn()
            }
            .onChange(of: bmsStore.realtime?.soc) { _, _ in refreshBMSOverlayBurnIn() }
            .onChange(of: bmsStore.realtime?.totalVoltage) { _, _ in refreshBMSOverlayBurnIn() }
            .onChange(of: bmsStore.realtime?.current) { _, _ in refreshBMSOverlayBurnIn() }
            .onChange(of: bmsStore.realtime?.power) { _, _ in refreshBMSOverlayBurnIn() }
            .onChange(of: bmsOverlayEnabled) { _, _ in refreshBMSOverlayBurnIn() }
            .onChange(of: bmsOverlayPosition) { _, _ in refreshBMSOverlayBurnIn() }
            .onChange(of: bmsOverlaySize) { _, _ in refreshBMSOverlayBurnIn() }
            .onChange(of: bmsOverlayFields) { _, _ in refreshBMSOverlayBurnIn() }
            .onChange(of: controller.phase) { _, phase in
                handlePhase(phase)
            }
            // CarPlay 主屏「车辆按钮」点按（requestUI）：退全屏并弹车辆信息页
            .onChange(of: controller.carUIRequestID) { _, id in
                guard id != nil else { return }
                showFullscreen = false
                showVehicleInfo = true
            }
            .sheet(isPresented: $showExport) {
                if let exportURL {
                    ActivitySheet(url: exportURL)
                }
            }
            .sheet(isPresented: $showVehicleInfo) { vehicleInfoSheet }
            .sheet(isPresented: $showSettings) { settingsSheet }
            .onChange(of: showSettings) { _, shown in
                if !shown { displayNeedsRestart = false }
            }
            .sheet(isPresented: $showLogs) { logsSheet }
            .onChange(of: showFullscreen) { _, active in
                handleFullscreenToggle(active)
            }
            // 回后台自动切画中画：画面已出且画中画未激活时才启动（已开启
            // canStartPictureInPictureAutomaticallyFromInline，无需用户手势）
            .onChange(of: scenePhase) { _, phase in
                handleScenePhase(phase)
            }
            .fullScreenCover(isPresented: $showFullscreen) {
                fullscreenView
            }
    }

    private var qrScanSheet: some View {
        QRCodeScanSheet { ssid, password, _ in
            guard let ssid, !ssid.isEmpty else { return }
            store.wifiSSID = ssid
            if let password, !password.isEmpty {
                store.wifiPassword = password
            }
            store.commitWiFi()
            wifiSaved = true
            controller.appendLog("已从二维码回填 Wi-Fi「\(ssid)」")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                wifiSaved = false
            }
        }
    }

    /// 全屏开合：退出恢复竖屏 + 主动要关键帧防预览黑屏
    private func handleFullscreenToggle(_ active: Bool) {
        if !active {
            fullscreenLandscape = false
            setFullscreenLandscape(false)
            controller.requestKeyFrame()
        }
    }

    /// 回后台自动画中画
    private func handleScenePhase(_ phase: ScenePhase) {
        guard phase == .background,
              controller.hasVideo,
              !controller.isPictureInPictureActive,
              !showFullscreen else { return }
        _ = controller.startPictureInPicture()
    }

    /// Wi-Fi 未连上仪表热点时自动弹设置（启动预检里调用）
    private func openSettingsForWiFiIfNeeded() {
        let current = store.currentSSID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolved = store.resolvedSSID
        // 已定位到当前 Wi-Fi 且与预设一致 → 不打扰
        if !current.isEmpty, current == resolved { return }
        showSettings = true
        controller.appendLog("未检测到仪表热点 Wi-Fi，已自动打开设置")
    }

    // MARK: - 预览区（第一交互面）

    /// 画面宽高比（跟随 CarPlay 设置里的分辨率档位）
    private var streamAspect: CGFloat {
        CGFloat(CPDisplayConfig.width) / CGFloat(CPDisplayConfig.height)
    }

    /// 出画前是同尺寸占位框；出画后卡片只作展示（点击不再误触全屏），
    /// 全屏 / 画中画入口在画面下方的操作行，全屏内才是直接触控的操作面。
    @ViewBuilder
    private var previewSection: some View {
        VStack(spacing: 10) {
        Group {
        if controller.hasVideo {
            // 全屏呈现期间卡片停喂数据：同一帧不再两路解码
            // 卡片触摸直接转发 CarPlay（点击不再误触全屏，全屏走下方按钮）
            CPPreviewView(controller: controller, paused: showFullscreen, interactive: true)
                .aspectRatio(streamAspect, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .modifier(AmbientGlowModifier(cornerRadius: 18, color: ambientGlowColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
                .overlay {
                    GeometryReader { geo in
                        if bmsOverlayEnabled {
                            BMSOverlayCard(
                                realtime: bmsStore.realtime,
                                connected: ble.isConnected(.bms),
                                size: bmsOverlaySize,
                                fields: bmsOverlayFields
                            )
                            .frame(width: geo.size.width * bmsOverlaySize.widthRatio)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: bmsOverlayPosition.alignment)
                            .padding(10)
                            .allowsHitTesting(false)
                        }
                    }
                }

            // 全屏 / 画中画操作行（入口不放在画面上，避免误触）
            HStack(spacing: 10) {
                previewActionButton(icon: "arrow.up.left.and.arrow.down.right",
                                    title: "全屏操作", tint: Theme.brand) {
                    showFullscreen = true
                }
                previewActionButton(icon: "pip.enter", title: "画中画", tint: Theme.teal) {
                    _ = controller.startPictureInPicture()
                }
            }
        } else {
            // 启动前占位：与出画后的预览同比例，流程视觉不断档
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.surface.opacity(0.55))
                .aspectRatio(streamAspect, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Theme.tertiary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                )
                .overlay {
                    VStack(spacing: 10) {
                        Image(systemName: controller.phase.isRunning ? "iphone.gen3.radiowaves.left.and.right" : "car.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(phaseColor.opacity(0.7))
                        Text(controller.phase.isRunning ? "正在连接，画面就绪后显示在这里" : "启动后画面显示在这里")
                            .font(Theme.footnote)
                            .foregroundStyle(Theme.secondary)
                        Text("出画后点「全屏操作」即可直接触控")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.tertiary)
                    }
                }
        }
        }
        // 主页面 16pt 边距内再外扩 8pt：预览栏更宽更大
        .padding(.horizontal, -8)
        }
    }

    /// 预览下方操作行的宽按钮
    private func previewActionButton(icon: String, title: String, tint: Color,
                                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
    }

    // MARK: - 氛围光卡片（画面周边一圈随保护板参数变色）

    private var ambientGlowCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                settingsIconTitle("画面周边氛围光", icon: "rays", tint: Theme.orange)
                Text("画面边缘一圈氛围色跟随保护板参数联动：负载越高越偏红，一眼看出功率 / 电流变化。卡片与全屏、投到仪表的画面同步生效。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                chipRow("联动模式", tint: Theme.orange,
                        items: BMSOverlayConfig.GlowMode.allCases.map(\.title),
                        currentIndex: BMSOverlayConfig.GlowMode.allCases
                            .firstIndex(of: ambientGlowMode) ?? 0) { index in
                    ambientGlowMode = BMSOverlayConfig.GlowMode.allCases[index]
                    BMSOverlayConfig.glowMode = ambientGlowMode
                }

                if ambientGlowMode != .off {
                    HStack {
                        Text("满载值")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.label)
                        Text("达到该\(ambientGlowMode == .power ? "功率(W)" : "电流(A)")时氛围最红")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiary)
                        Spacer()
                        Stepper(
                            "\(Int(ambientGlowMax))",
                            onIncrement: {
                                ambientGlowMax = min(2000, ambientGlowMax + 10)
                                BMSOverlayConfig.glowMaxValue = ambientGlowMax
                            },
                            onDecrement: {
                                ambientGlowMax = max(10, ambientGlowMax - 10)
                                BMSOverlayConfig.glowMaxValue = ambientGlowMax
                            }
                        )
                        .fixedSize()
                    }
                }
            }
        }
    }

    // MARK: - Wi-Fi 预设

    /// 标题右侧圆形图标按钮
    private func circleIcon(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.brand)
                .frame(width: 36, height: 36)
                .background(Theme.surfaceAlt, in: Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.92, brightness: 0))
        .accessibilityLabel(label)
    }

    // MARK: - 车辆信息页（CarPlay 主屏车辆按钮点按后弹出）

    @State private var refreshingInfo = false

    private var vehicleInfoSheet: some View {
        SheetShell(
            title: "车辆信息",
            subtitle: "在 CarPlay 主屏点按车辆按钮打开",
            onClose: { showVehicleInfo = false },
            trailing: {
                Button {
                    refreshInfo()
                } label: {
                    Group {
                        if refreshingInfo {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .foregroundStyle(Theme.brand)
                    .frame(width: 36, height: 36)
                    .background(Theme.surfaceAlt, in: Circle())
                }
                .disabled(refreshingInfo)
                .accessibilityLabel("刷新车辆数据")
            }
        ) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let vehicle = model.selectedVehicle {
                        AppleCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 10) {
                                    Image(systemName: "car.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Theme.brand)
                                        .frame(width: 28)
                                    Text(vehicle.name)
                                        .font(Theme.headline)
                                        .foregroundStyle(Theme.label)
                                    Spacer(minLength: 0)
                                    StatusPill(text: vehicle.isOnline ? "在线" : "离线",
                                               color: vehicle.isOnline ? Theme.green : Theme.secondary)
                                }
                                Divider()
                                vehicleInfoRow("battery.100percent", "电量",
                                               "\(vehicle.soc)% · 续航 \(vehicle.rangeKm) km")
                                vehicleInfoRow("bolt.fill", "充电状态",
                                               vehicle.isCharging ? "充电中" : "未充电")
                                vehicleInfoRow("lock.fill", "锁车状态",
                                               vehicle.isLocked ? "已锁车" : "已解锁")
                                if let tire = model.tire {
                                    if let front = tire.frontBar, let rear = tire.rearBar {
                                        vehicleInfoRow("gauge.high", "胎压",
                                                       String(format: "前 %.1f bar · 后 %.1f bar", front, rear))
                                    }
                                    if let front = tire.frontTemp, let rear = tire.rearTemp {
                                        vehicleInfoRow("thermometer.medium", "胎温",
                                                       String(format: "前 %.0f℃ · 后 %.0f℃", front, rear))
                                    }
                                }
                                if let battery = model.liveBatteryOfSelected {
                                    vehicleInfoRow("bolt.horizontal.fill", "电池电压",
                                                   String(format: "%.1f V", battery.voltage))
                                    if let power = battery.power, power > 0 {
                                        vehicleInfoRow("waveform.path.ecg", "实时功率",
                                                       String(format: "%.0f W", power))
                                    }
                                    if let current = battery.current, current > 0 {
                                        vehicleInfoRow("arrow.up.arrow.down", "实时电流",
                                                       String(format: "%.1f A", current))
                                    }
                                    vehicleInfoRow("thermometer.medium", "电池温度",
                                                   String(format: "%.1f ℃", battery.temperature))
                                }
                                if let updated = model.lastUpdatedAt {
                                    vehicleInfoRow("clock.arrow.circlepath", "数据更新于",
                                                   DateFormatter.localizedString(from: updated,
                                                                                dateStyle: .none, timeStyle: .short))
                                }
                            }
                        }
                    } else {
                        AppleCard(padding: 16) {
                            Text("暂无车辆数据（未登录或列表未加载）")
                                .font(Theme.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                    }

                    AppleCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                Image(systemName: "carplay")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Theme.brand)
                                    .frame(width: 28)
                                Text("CarPlay 状态")
                                    .font(Theme.headline)
                                    .foregroundStyle(Theme.label)
                                Spacer(minLength: 0)
                            }
                            Divider()
                            vehicleInfoRow("dot.radiowaves.left.and.right", "连接",
                                           controller.phase.label)
                            vehicleInfoRow("gauge.with.needle", "极核仪表投屏",
                                           controller.zeehoSpecText)
                        }
                    }
                }
                .padding(.horizontal, Theme.page)
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
            .background(Theme.groupedBackground)
        }
        .sheetChrome()
        .onAppear {
            // 打开即补一次车辆数据，避免图标/文字因数据未加载而空白
            if model.selectedVehicle == nil {
                Task { await model.loadVehicles() }
            }
            refreshInfo()
        }
    }

    /// 车辆信息页刷新：轻量轮询（电池+详情+胎压），不刷车辆列表
    private func refreshInfo() {
        guard !refreshingInfo else { return }
        refreshingInfo = true
        Task {
            await model.refreshQuiet()
            refreshingInfo = false
        }
    }

    private func vehicleInfoRow(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .frame(width: 24)
            Text(title)
                .font(Theme.footnote)
                .foregroundStyle(Theme.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(Theme.footnote.weight(.semibold))
                .foregroundStyle(Theme.label)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
        }
    }

    // MARK: - 运行日志弹窗（完整列表 + 导出 / 清空 / 复制）

    private var logsSheet: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 16) {
                        Button {
                            exportURL = MirrorLogStore.exportFile()
                            showExport = exportURL != nil
                        } label: {
                            Label("导出", systemImage: "square.and.arrow.up")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Button {
                            UIPasteboard.general.string = controller.logs.joined(separator: "\n")
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Button {
                            controller.clearLogs()
                            MirrorLogStore.clearAll()
                        } label: {
                            Label("清空", systemImage: "trash")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Spacer()
                    }

                    if controller.logs.isEmpty {
                        Text("暂无日志")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(Array(controller.logs.suffix(200).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Theme.groupedBackground)
            .navigationTitle("运行日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showLogs = false } }
            }
        }
    }

    /// 设置弹窗：无分区小标题，顺序 = Wi-Fi 预设 → 画面 → 输出 → 其他（叠画/氛围光）。
    private var settingsSheet: some View {
        SheetShell(
            title: "CarPlay 设置",
            onClose: { showSettings = false }
        ) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    settingsHeroBanner
                    wifiSetupCard
                    displayConfigCard
                    outputSettingsCard
                    bmsOverlaySettingsCard
                    ambientGlowCard
                }
                .padding(.horizontal, Theme.page)
                .padding(.top, 4)
                .padding(.bottom, 36)
            }
            .background(Theme.groupedBackground)
        }
        .sheetChrome()
        // 扫码弹窗挂在内层 Wi-Fi 卡上：从设置弹窗内部弹出（叠加呈现），
        // 挂在外层会与设置弹窗抢同一呈现通道，表现为「关掉设置才弹扫码」
        .sheet(isPresented: $showQRScan) { qrScanSheet }
    }

    /// 顶部氛围条：当前分辨率 / 叠画状态一览
    private var settingsHeroBanner: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: 0x0B1220),
                            Color(hex: 0x16324A),
                            Theme.brand.opacity(0.55)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            // 假预览比例窗
            HStack(alignment: .bottom, spacing: 14) {
                ZStack(alignment: bmsOverlayPosition.alignment) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .overlay(
                            Image(systemName: "car.side.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.22))
                        )
                    if bmsOverlayEnabled {
                        BMSOverlayCard(
                            realtime: bmsStore.realtime,
                            connected: ble.isConnected(.bms),
                            size: .compact,
                            fields: bmsOverlayFields,
                            compactChrome: true
                        )
                        .scaleEffect(0.72, anchor: bmsOverlayPosition.unitPoint)
                        .padding(6)
                    }
                }
                .frame(width: 168, height: 168 / streamAspect)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 8) {
                    Text("实时预览布局")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("\(CPDisplayConfig.resolution.rawValue) · \(CPDisplayConfig.fps.title)")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 6) {
                        Circle()
                            .fill(bmsOverlayEnabled ? Theme.green : Color.white.opacity(0.35))
                            .frame(width: 7, height: 7)
                        Text(bmsOverlayEnabled ? "BMS 叠画已开 · \(bmsOverlayPosition.title)" : "BMS 叠画关闭")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 2)
                Spacer(minLength: 0)
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 132)
    }

    /// 画面参数卡：分辨率 / 帧率 / 外观 / 图标大小（对齐 CarWithin 参数面）。
    /// chip 点选式选择器（整行均分、选中高亮、即时生效项带小注），
    /// 不用 segmented（部分系统版本崩溃案例）。
    private var displayConfigCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 14) {
                settingsIconTitle("画面参数", icon: "rectangle.ratio.16.to.9", tint: Theme.brand)

                chipRow("分辨率", tint: Theme.brand,
                        items: CPDisplayConfig.Resolution.allCases.map(\.rawValue),
                        currentIndex: CPDisplayConfig.Resolution.allCases
                            .firstIndex(of: CPDisplayConfig.resolution) ?? 1) { index in
                    CPDisplayConfig.resolution = CPDisplayConfig.Resolution.allCases[index]
                    displayNeedsRestart = true
                }
                Text("当前输出 \(CPDisplayConfig.width) × \(CPDisplayConfig.height) px")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.top, -6)

                chipRow("帧率", tint: Theme.green,
                        items: CPDisplayConfig.FPS.allCases.map(\.title),
                        currentIndex: CPDisplayConfig.FPS.allCases
                            .firstIndex(of: CPDisplayConfig.fps) ?? 0) { index in
                    CPDisplayConfig.fps = CPDisplayConfig.FPS.allCases[index]
                    displayNeedsRestart = true
                }

                chipRow("外观", tint: Theme.teal,
                        items: CPDisplayConfig.Appearance.allCases.map(\.title),
                        symbols: ["circle.lefthalf.filled", "sun.max.fill", "moon.fill"],
                        currentIndex: CPDisplayConfig.Appearance.allCases
                            .firstIndex(of: CPDisplayConfig.appearance) ?? 0) { index in
                    CPDisplayConfig.appearance = CPDisplayConfig.Appearance.allCases[index]
                    // 白天/夜间实时切换 CarPlay 界面；跟随系统需重启 CarPlay
                    controller.applyCarPlayAppearance()
                }

                chipRow("图标大小", tint: Theme.orange,
                        items: CPDisplayConfig.IconSize.allCases.map(\.title),
                        circleSizes: [13, 10, 8, 6],
                        currentIndex: CPDisplayConfig.IconSize.allCases
                            .firstIndex(of: CPDisplayConfig.iconSize) ?? 1) { index in
                    CPDisplayConfig.iconSize = CPDisplayConfig.IconSize.allCases[index]
                    displayNeedsRestart = true
                }
                Text("图标大小 = 声明给手机的屏幕物理宽度（\(CPDisplayConfig.widthPhysicalMM) mm）")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.top, -6)

                if displayNeedsRestart {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .bold))
                        Text("画面参数已修改 · 重启 CarPlay 后生效")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Theme.orange)
                    .padding(10)
                    .background(Theme.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Text("外观可实时切换；分辨率 / 帧率 / 图标大小在重启 CarPlay 后生效。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 「标题 + 整行 chip 组」选择器：选中项填充主题色，
    /// 可选 symbols（SF Symbol 前缀）或 circleSizes（圆形大小预览，图标大小档用）。
    private func chipRow(_ title: String,
                         tint: Color,
                         items: [String],
                         symbols: [String]? = nil,
                         circleSizes: [CGFloat]? = nil,
                         currentIndex: Int,
                         action: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.label)
            HStack(spacing: 8) {
                ForEach(items.indices, id: \.self) { index in
                    let selected = index == currentIndex
                    Button {
                        guard index != currentIndex else { return }
                        action(index)
                    } label: {
                        HStack(spacing: 5) {
                            if let symbols, index < symbols.count {
                                Image(systemName: symbols[index])
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            if let circleSizes, index < circleSizes.count {
                                Circle()
                                    .fill(selected ? Color.white.opacity(0.92) : Theme.secondary.opacity(0.45))
                                    .frame(width: circleSizes[index], height: circleSizes[index])
                            }
                            Text(items[index])
                                .font(.system(size: 12.5, weight: selected ? .bold : .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(selected ? Color.white : Theme.label)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected ? tint : Theme.surfaceAlt)
                        )
                    }
                    .buttonStyle(PressableStyle(scale: 0.96, brightness: 0))
                }
            }
        }
    }

    private func settingsIconTitle(_ title: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint))
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.label)
            Spacer(minLength: 0)
        }
    }

    /// BMS 叠画：实时预览与调节合并一块（对位置/尺寸/字段的修改即时反映在预览里）。
    private var bmsOverlaySettingsCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.green))
                    Text("BMS 叠画")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer(minLength: 8)
                    Toggle("", isOn: $bmsOverlayEnabled)
                        .labelsHidden()
                        .tint(Theme.green)
                        .onChange(of: bmsOverlayEnabled) { _, value in
                            BMSOverlayConfig.enabled = value
                        }
                }

                // 实时预览：深色"车机画面" mock，叠画按当前位置/尺寸/字段即时渲染
                ZStack(alignment: bmsOverlayPosition.alignment) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(red: 0.07, green: 0.10, blue: 0.15))
                    if bmsOverlayEnabled {
                        BMSOverlayCard(
                            realtime: bmsStore.realtime,
                            connected: ble.isConnected(.bms),
                            size: bmsOverlaySize,
                            fields: bmsOverlayFields,
                            compactChrome: true
                        )
                        .frame(width: 320 * bmsOverlaySize.widthRatio)
                        .padding(10)
                    } else {
                        Text("未叠加 · 画面保持纯净 CarPlay")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )

                if bmsOverlayEnabled {
                    // 位置：一行四个角标按钮
                    HStack(spacing: 8) {
                        ForEach(BMSOverlayConfig.Position.allCases) { pos in
                            Button {
                                bmsOverlayPosition = pos
                                BMSOverlayConfig.position = pos
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: pos.icon)
                                        .font(.system(size: 15, weight: .semibold))
                                    Text(pos.title)
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(bmsOverlayPosition == pos ? Color.white : Theme.label)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(bmsOverlayPosition == pos ? Theme.green : Theme.surfaceAlt)
                                )
                            }
                            .buttonStyle(PressableStyle(scale: 0.96, brightness: 0))
                        }
                    }

                    // 尺寸 + 字段（两列并排，紧凑）
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("尺寸")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.secondary)
                            ForEach(BMSOverlayConfig.Size.allCases) { item in
                                Button {
                                    bmsOverlaySize = item
                                    BMSOverlayConfig.size = item
                                } label: {
                                    Text(item.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(bmsOverlaySize == item ? Color.white : Theme.label)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 32)
                                        .background(
                                            Capsule().fill(bmsOverlaySize == item ? Theme.brand : Theme.surfaceAlt)
                                        )
                                }
                                .buttonStyle(PressableStyle(scale: 0.96, brightness: 0))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("字段")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.secondary)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                                ForEach(BMSOverlayConfig.Field.allCases) { field in
                                    let on = bmsOverlayFields.contains(field)
                                    Button {
                                        var next = bmsOverlayFields
                                        if on {
                                            guard next.count > 1 else { return }
                                            next.remove(field)
                                        } else {
                                            next.insert(field)
                                        }
                                        bmsOverlayFields = next
                                        BMSOverlayConfig.fields = next
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: field.icon)
                                                .font(.system(size: 10, weight: .semibold))
                                            Text(field.title)
                                                .font(.system(size: 11, weight: .semibold))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.8)
                                        }
                                        .foregroundStyle(on ? Theme.brand : Theme.secondary)
                                        .padding(.horizontal, 6)
                                        .frame(height: 30)
                                        .frame(maxWidth: .infinity)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(on ? Theme.brand.opacity(0.12) : Theme.surfaceAlt)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(on ? Theme.brand.opacity(0.35) : Color.clear, lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(PressableStyle(scale: 0.96, brightness: 0))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !ble.isConnected(.bms) {
                        HStack(spacing: 8) {
                            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                                .foregroundStyle(Theme.orange)
                            Text("尚未连接保护板：预览为占位数据，连接后自动刷新。")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .background(Theme.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    /// 「标题 ··· 当前值」行：点开弹菜单
    private func displayMenuRow<Options: View>(
        _ title: String, current: String,
        @ViewBuilder options: () -> Options
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.label)
            Spacer(minLength: 8)
            Menu {
                options()
            } label: {
                HStack(spacing: 4) {
                    Text(current)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.brand)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.tertiary)
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Theme.brand.opacity(0.10), in: Capsule())
            }
        }
    }

    // MARK: - Wi-Fi 预设卡片（防抖自动保存 + 显式保存按钮 + 记忆状态）

    private var wifiSetupCard: some View {
        AppleCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "wifi")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.teal))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Wi-Fi 预设")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.label)
                        Text(store.currentSSID.map { "已检测：\($0)" }
                              ?? (store.locationDenied
                                  ? "定位被拒，请手填名称"
                                  : "可手填；须与手机当前网络一致"))
                            .font(Theme.caption)
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                    Button {
                        showQRScan = true
                    } label: {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.teal)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Theme.teal.opacity(0.12)))
                    }
                    .buttonStyle(PressableStyle(scale: 0.9, brightness: 0))
                    .accessibilityLabel("扫码读取 Wi-Fi")
                    Button { store.detectSSID() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Theme.surfaceAlt))
                    }
                    .buttonStyle(PressableStyle(scale: 0.9, brightness: 0))
                }

                TextField("Wi-Fi 名称（SSID）", text: $store.wifiSSID)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: store.wifiSSID) { _, _ in scheduleWifiSave() }

                SecureField("Wi-Fi 密码（开放网络留空，否则 8–63 位）", text: $store.wifiPassword)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: store.wifiPassword) { _, _ in scheduleWifiSave() }

                // 记忆状态行 + 显式保存按钮：
                // 名称/密码持久化（密码按 SSID 存钥匙串），启动 CarPlay 自动使用
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: hasRememberedWiFi
                              ? "checkmark.seal.fill" : "square.and.arrow.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(hasRememberedWiFi ? Theme.green : Theme.secondary)
                        Text(hasRememberedWiFi
                             ? "已记忆「\(store.resolvedSSID)」\(store.rememberedPassword ? "· 含密码" : "")"
                             : wifiSaved ? "已保存" : "尚未记忆")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(hasRememberedWiFi ? Theme.green : Theme.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button {
                        wifiSaveTask?.cancel()
                        store.commitWiFi()
                        withAnimation(.easeOut(duration: 0.2)) { wifiSaved = true }
                        Task {
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            await MainActor.run { wifiSaved = false }
                        }
                    } label: {
                        Label("保存", systemImage: "square.and.arrow.down")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 32)
                            .background(Theme.teal, in: Capsule())
                    }
                    .buttonStyle(PressableStyle(scale: 0.95, brightness: 0))
                }
                Text("保存后下次启动自动带出；加入仪表热点请在系统设置完成。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    /// 名称与密码是否都已持久化（名称在 UserDefaults，密码按 SSID 存钥匙串）
    private var hasRememberedWiFi: Bool {
        !store.resolvedSSID.isEmpty
            && UserDefaults.standard.string(forKey: "cp.wifi.ssid") == store.resolvedSSID
            && (store.rememberedPassword || MirrorStore.savedPassword(for: store.resolvedSSID) != nil)
    }

    // MARK: - 启动卡（自检并入进度：点启动立即响应）

    private var launchCard: some View {
        AppleCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [phaseColor.opacity(0.35), phaseColor.opacity(0.1)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        Image(systemName: "car.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(phaseColor)
                    }
                    .frame(width: 52, height: 52)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("启动本机 CarPlay")
                            .font(Theme.headline)
                            .foregroundStyle(Theme.label)
                        Text(controller.hasVideo
                             ? "本地预览与触控可用"
                             : "点启动立即进进度，自检自动完成")
                            .font(Theme.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                    StatusPill(text: controller.phase.label,
                               color: phaseColor,
                               pulsing: awaitingPicture)
                }

                if !controller.hasVideo {
                    PhaseStepTracker(steps: Self.startupSteps,
                                     completed: startupProgress.completed,
                                     active: startupProgress.active,
                                     failed: startupProgress.failed,
                                     accent: phaseColor)

                    if let checkFailure {
                        // 自检硬性失败：红色软底行内联原因，改完条件直接再点启动
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "xmark.octagon.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.red)
                            Text(checkFailure)
                                .font(Theme.footnote)
                                .foregroundStyle(Theme.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .background(Theme.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.brand)
                            Text(connectionGuide)
                                .font(Theme.footnote)
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .background(Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                if showStartupHint {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Theme.orange)
                        Text("已发 0x4301 但仍无控制连接时：核对 Wi-Fi 名/密码是否与当前网络完全一致，并确认本地网络已授权。")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(Theme.orange.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if case .liveFallback = controller.phase {
                    Button {
                        controller.retryBootstrap()
                    } label: {
                        Label("重试本机 CarPlay 引导", systemImage: "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.brand)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(Theme.brand.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
                    }
                    .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
                }

                startButton
            }
        }
    }

    // MARK: - 输出设置（画面输出到哪：本机预览，可选投到极核仪表）

    private var outputSettingsCard: some View {
        AppleCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "tv.and.hifispeaker.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.orange))
                    Text("输出设置")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer(minLength: 0)
                    if store.castToZeeho {
                        if controller.zeehoStatus.hasPrefix("失败") {
                            Button {
                                controller.retryDashboardLink()
                            } label: {
                                Label("重试", systemImage: "arrow.clockwise")
                                    .font(Theme.caption.weight(.semibold))
                                    .foregroundStyle(Theme.brand)
                            }
                            .buttonStyle(PressableStyle(scale: 0.92, brightness: 0))
                        }
                        StatusPill(text: controller.zeehoStatus,
                                   color: controller.zeehoStatus == "投屏中" ? Theme.green : Theme.secondary)
                    }
                }

                Toggle("投到极核仪表", isOn: $store.castToZeeho)
                    .font(Theme.footnote.weight(.semibold))
                    .foregroundStyle(Theme.label)
                    .tint(Theme.brand)
                    .onChange(of: store.castToZeeho) { _, value in
                        store.commitCastToZeeho()
                        controller.setCastToZeeho(value)
                    }

                if !store.castToZeeho {
                    Text("关闭时只在本机出画面；仪表 IP、车型与裁剪在开启后显示。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondary)
                }

                if store.castToZeeho {
                    // 投屏参数（对齐 CarWithin 极核枚举）：帧率 / 码率 / 编码档，重启 CarPlay 生效
                    VStack(alignment: .leading, spacing: 8) {
                        Text("投屏参数")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.secondary)
                        displayMenuRow("帧率", current: CPDisplayConfig.zeehoFPS.title) {
                            ForEach(CPDisplayConfig.ZeehoFPS.allCases) { item in
                                Button {
                                    CPDisplayConfig.zeehoFPS = item
                                } label: {
                                    Label(item.title, systemImage: CPDisplayConfig.zeehoFPS == item ? "checkmark" : "circle")
                                }
                            }
                        }
                        displayMenuRow("码率", current: CPDisplayConfig.zeehoBitrate.title) {
                            ForEach(CPDisplayConfig.ZeehoBitrate.allCases) { item in
                                Button {
                                    CPDisplayConfig.zeehoBitrate = item
                                } label: {
                                    Label(item.title, systemImage: CPDisplayConfig.zeehoBitrate == item ? "checkmark" : "circle")
                                }
                            }
                        }
                        displayMenuRow("编码档位", current: CPDisplayConfig.zeehoProfile.title) {
                            ForEach(CPDisplayConfig.ZeehoProfile.allCases) { item in
                                Button {
                                    CPDisplayConfig.zeehoProfile = item
                                } label: {
                                    Label(item.title, systemImage: CPDisplayConfig.zeehoProfile == item ? "checkmark" : "circle")
                                }
                            }
                        }
                        Text("自动码率 = 2.5Mbps × 帧率/25；Main 档同码率文字更清晰。修改后重启 CarPlay 生效。")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "gauge.with.needle")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.brand)
                            .frame(width: 24)
                        TextField("仪表 IP，如 192.168.0.1", text: $store.dashboardIP)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.decimalPad)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onChange(of: store.dashboardIP) { _, _ in store.commitDashboardIP() }
                        Menu {
                            Picker("裁剪", selection: $store.cropMode) {
                                Text("居中裁剪").tag("crop")
                                Text("完整画面").tag("fit")
                            }
                        } label: {
                            Image(systemName: "crop.rotate")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                                .frame(width: 36, height: 36)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Theme.surfaceAlt))
                        }
                        .onChange(of: store.cropMode) { _, value in
                            store.commitCropMode()
                            controller.setCropMode(value)
                        }
                    }

                    // 目标车辆：芯片点选（自动适配 + 车型档案），选择即记忆并热切换
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "car.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.brand)
                            Text("目标车辆")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.secondary)
                            Spacer(minLength: 0)
                            if controller.zeehoModelID != "auto" {
                                Label("已记忆", systemImage: "checkmark.seal.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.green)
                            }
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(CPMirrorController.zeehoModels, id: \.id) { model in
                                let selected = controller.zeehoModelID == model.id
                                Button {
                                    controller.setZeehoModel(model.id)
                                } label: {
                                    Text(model.name)
                                        .font(.system(size: 12.5, weight: selected ? .bold : .semibold))
                                        .foregroundStyle(selected ? Color.white : Theme.label)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 34)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(selected ? Theme.brand : Theme.surfaceAlt)
                                        )
                                }
                                .buttonStyle(PressableStyle(scale: 0.96, brightness: 0))
                            }
                        }
                        HStack(spacing: 6) {
                            Image(systemName: "gauge.with.needle")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                            Text(controller.zeehoModelID == "auto"
                                 ? "投屏规格随仪表协商自动适配"
                                 : "已选 \(controller.zeehoModelName) · 规格按所选车型协商，异常时回退自适应")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    /// 阶段配色：出画=绿，失败/缺身份=红，回退=橙，其余=蓝
    private var phaseColor: Color {
        switch controller.phase {
        case .localStreaming, .streaming: return Theme.green
        case .failed, .identityMissing: return Theme.red
        case .liveFallback, .stopped: return Theme.orange
        default: return Theme.brand
        }
    }

    /// 处于「已启动但还没出画面」的阶段——用于延迟排障提示
    private var awaitingPicture: Bool {
        switch controller.phase {
        case .starting, .transportReady, .linkConnected, .authenticated,
             .identified, .sessionRequested, .waitingControl, .controlConnected:
            return true
        default:
            return false
        }
    }

    // MARK: - 启动步骤与进度

    static let phaseSteps = ["配件端点", "iAP2 链路", "配件认证", "配件识别", "会话请求", "控制连接", "画面输出"]
    /// 启动全流程：自检是第 0 步——点启动立即进进度，自检不再挡在按钮前面
    static let startupSteps = ["自检"] + phaseSteps

    /// 启动进度（相对 startupSteps）：自检中=第 0 步进行中；
    /// 自检硬性失败=第 0 步染红；之后随引导阶段逐格点亮。
    private var startupProgress: (completed: Int, active: Int, failed: Bool) {
        if let checkFailure { return (0, -1, true) }
        if runningChecks { return (0, 0, false) }
        switch controller.phase {
        case .idle, .stopped:
            return (0, -1, false)
        default:
            break
        }
        let base = phaseProgress
        if base.failed { return (0, -1, true) }
        if base.completed >= Self.phaseSteps.count { return (Self.startupSteps.count, -1, false) }
        return (base.completed + 1, base.active >= 0 ? base.active + 1 : -1, false)
    }

    private var phaseProgress: (completed: Int, active: Int, failed: Bool) {
        switch controller.phase {
        case .idle, .stopped: return (0, -1, false)
        case .identityMissing: return (0, -1, true)
        case .starting: return (0, 0, false)
        case .transportReady: return (1, 1, false)
        case .linkConnected: return (2, 2, false)
        case .authenticated: return (3, 3, false)
        case .identified: return (4, 4, false)
        case .sessionRequested, .waitingControl: return (5, 5, false)
        case .controlConnected: return (6, 6, false)
        case .localStreaming: return (7, -1, false)
        case .streaming: return (7, -1, false)
        case .liveFallback, .failed: return (0, -1, true)
        }
    }

    private var connectionGuide: String {
        if case .identityMissing = controller.phase {
            return "需要 CarPlay 配件身份，请把身份三件套放入「文件」App 的 JiheDrive/IdentityImport/ 目录。"
        }
        if case .failed(let reason) = controller.phase {
            return reason
        }
        if let checkFailure {
            return "自检未通过，修正上方问题后重新点启动。"
        }
        let ssid = store.resolvedSSID
        if !ssid.isEmpty {
            return "将使用 Wi-Fi「\(ssid)」发起会话。先出本机画面，需要投仪表时在下方「输出设置」开启。"
        }
        return "请先连上 Wi-Fi/仪表热点，并点右上角「Wi-Fi 预设」填写名称与密码，否则 iPhone 无法回连控制端口。"
    }

    private func refreshBMSOverlayBurnIn() {
        BMSOverlayBurnIn.shared.refresh(
            realtime: bmsStore.realtime,
            connected: ble.isConnected(.bms),
            enabled: bmsOverlayEnabled,
            position: bmsOverlayPosition,
            size: bmsOverlaySize,
            fields: bmsOverlayFields
        )
    }

    /// 启动阶段计时：5 秒还没出画面才显示提示；出画/停止后清除
    private func handlePhase(_ phase: CPMirrorController.Phase) {
        switch phase {
        case .starting, .transportReady, .linkConnected:
            guard startupHintTask == nil else { return }
            let task = Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    if awaitingPicture { showStartupHint = true }
                }
            }
            startupHintTask = task
        case .localStreaming, .streaming, .failed, .stopped, .idle,
             .identityMissing, .liveFallback:
            startupHintTask?.cancel()
            startupHintTask = nil
            showStartupHint = false
        default:
            break
        }
    }

    // MARK: - 启动按钮

    private var startButton: some View {
        Button {
            if controller.phase.isRunning {
                controller.stop()
            } else {
                startMirror()
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: controller.phase.isRunning ? "stop.fill" : "play.fill")
                Text(controller.phase.isRunning ? "停止 CarPlay" : "启动本机 CarPlay")
                    .font(Theme.headline)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
                    .fill(controller.phase.isRunning ? AnyShapeStyle(Theme.red) : AnyShapeStyle(Theme.brand))
            )
        }
        .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
    }

    /// 启动：点按钮立即进进度（自检 = 第 0 步），自检通过自动继续发起会话；
    /// 硬性失败内联展示原因，不再弹窗打断。
    @MainActor
    private func startMirror() {
        checkFailure = nil
        Task {
            // 权限在这一步才请求：本地网络（CarPlay 会话必需）+ Wi-Fi 名称检测（定位）
            CPLocalNetworkGate.requestAuthorizationIfNeeded()
            store.detectSSID()
            // 先写入 Wi-Fi 预设，再自检——否则 StartSession 会因「未配置」直接失败
            store.commitWiFi()
            store.commitDashboardIP()
            store.commitCastToZeeho()

            let results = await runChecks()
            let hardFailures = results.filter { !$0.passed && !$0.warning }
            if !hardFailures.isEmpty {
                checkFailure = hardFailures
                    .map { "\($0.name)：\($0.detail)" }
                    .joined(separator: "\n")
                // Wi-Fi 预检不过 → 自动唤起设置让用户去连热点/回填
                if hardFailures.contains(where: { $0.name.contains("Wi-Fi") }) {
                    openSettingsForWiFiIfNeeded()
                }
                return
            }
            let localIP = CPMirrorDiagnostics.localIPv4() ?? ""
            guard !localIP.isEmpty else {
                checkFailure = "未获取到 Wi-Fi IP：请先在系统设置连接热点，再重新点启动。"
                return
            }
            controller.start(dashboardIP: store.dashboardIP, localIP: localIP,
                             castToZeeho: store.castToZeeho)
        }
    }

    // MARK: - 全屏（纯黑容器 + 5 秒淡出退出按钮）

    private var fullscreenView: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            // 等比缩放完整显示（不裁切上下/左右），翻转与否由用户点旋转按钮决定
            CPPreviewView(controller: controller, fullscreen: true) {
                reviveFullscreenExit()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                // 全屏内边缘氛围光（外扩光晕会被屏幕裁掉，用内圈发光）
                if let color = ambientGlowColor {
                    RoundedRectangle(cornerRadius: 0, style: .continuous)
                        .strokeBorder(color.opacity(0.55), lineWidth: 16)
                        .blur(radius: 26)
                        .allowsHitTesting(false)
                        .ignoresSafeArea()
                }
            }
            .overlay {
                GeometryReader { geo in
                    if bmsOverlayEnabled {
                        BMSOverlayCard(
                            realtime: bmsStore.realtime,
                            connected: ble.isConnected(.bms),
                            size: bmsOverlaySize,
                            fields: bmsOverlayFields
                        )
                        .frame(width: geo.size.width * bmsOverlaySize.widthRatio)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: bmsOverlayPosition.alignment)
                        .padding(16)
                        .allowsHitTesting(false)
                    }
                }
            }

            if exitButtonVisible {
                HStack(spacing: 10) {
                    // 翻转由用户自选：点按切换横竖屏（不强制、不自动）
                    Button {
                        fullscreenLandscape.toggle()
                        setFullscreenLandscape(fullscreenLandscape)
                    } label: {
                        Image(systemName: fullscreenLandscape
                              ? "rectangle.landscape.rotate" : "rectangle.portrait.rotate")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                            .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                    }
                    .buttonStyle(PressableStyle(scale: 0.92, brightness: 0))
                    .accessibilityLabel("旋转画面")

                    Button {
                        showFullscreen = false
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                            .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                    }
                    .buttonStyle(PressableStyle(scale: 0.92, brightness: 0))
                }
                .padding(16)
                .transition(.opacity)
            }
        }
        .onAppear {
            reviveFullscreenExit()
            // 翻转不自动：进全屏保持当前方向，用户点旋转按钮自选
        }
        .onDisappear {
            exitFadeTask?.cancel()
            exitFadeTask = nil
            exitButtonVisible = true
        }
    }

    /// 全屏自动横屏：门控放行横屏 + 请求几何旋转；退出时回到竖屏。
    /// 双保险：requestGeometryUpdate（iOS 16+）+ KVC 触发（兜底旧路径），
    /// 全部在主线程异步执行，避免与转场动画竞态导致旋转请求被吞。
    private func setFullscreenLandscape(_ landscape: Bool) {
        AppDelegate.orientationMask = landscape ? .landscape : .portrait
        DispatchQueue.main.async {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
            if landscape {
                try? scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                UIDevice.current.setValue(UIInterfaceOrientation.landscapeRight.rawValue, forKey: "orientation")
            } else {
                try? scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
                UIDevice.current.setValue(UIInterfaceOrientation.portrait.rawValue, forKey: "orientation")
            }
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }

    /// 全屏退出按钮：5 秒无操作淡出到消失，触摸画面立即恢复。
    private func reviveFullscreenExit() {
        exitFadeTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) { exitButtonVisible = true }
        exitFadeTask = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.3)) { exitButtonVisible = false }
            }
        }
    }

    /// 密码输入防抖自动保存，省掉「仅保存」按钮。
    private func scheduleWifiSave() {
        wifiSaveTask?.cancel()
        wifiSaveTask = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            store.commitWiFi()
            await MainActor.run { wifiSaved = true }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await MainActor.run { wifiSaved = false }
        }
    }

    // MARK: - 自检（并入启动进度，结果内联展示）

    private func runChecks() async -> [CPMirrorDiagnostics.CheckResult] {
        await MainActor.run { runningChecks = true }
        let results = await CPMirrorDiagnostics.preflight(
            dashboardIP: store.dashboardIP,
            includeDashboard: store.castToZeeho
        )
        await MainActor.run {
            checks = results
            runningChecks = false
        }
        MirrorLogStore.append("预检完成：" + results.map {
            "\($0.name)=\($0.passed ? "通过" : ($0.warning ? "提示" : "未通过"))"
        }.joined(separator: "，"))
        return results
    }


}

// MARK: - 启动步骤追踪器（分段胶囊进度）

/// 展示 CarPlay 引导的 7 个阶段：一排分段胶囊随完成度逐格点亮，
/// 下方单行文字说明当前步骤——不放一排小圆点，保持干净。
private struct PhaseStepTracker: View {
    let steps: [String]
    let completed: Int
    let active: Int
    let failed: Bool
    let accent: Color

    private var headline: String {
        if failed { return "连接未完成，可查看下方日志或重试" }
        if completed >= steps.count { return "连接完成，画面输出中" }
        let step = active >= 0 && active < steps.count ? steps[active] : steps.first ?? ""
        let ordinal = active >= 0 ? active + 1 : min(completed + 1, steps.count)
        return "第 \(ordinal)/\(steps.count) 步 · \(step)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, _ in
                    Capsule()
                        .fill(segmentColor(index))
                        .frame(height: 8)
                        .frame(maxWidth: .infinity)
                }
            }

            HStack(spacing: 6) {
                if failed {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(accent)
                } else if completed >= steps.count {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.green)
                } else if active >= 0 {
                    Circle()
                        .fill(accent)
                        .frame(width: 6, height: 6)
                        .opacity(pulsing ? 0.35 : 1)
                }
                Text(headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .font(Theme.caption)
            .foregroundStyle(failed ? accent : Theme.secondary)
        }
        .animation(.easeInOut(duration: 0.3), value: completed)
        .animation(.easeInOut(duration: 0.3), value: active)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        }
    }

    @State private var pulsing = false

    private func segmentColor(_ index: Int) -> Color {
        if index < completed { return Theme.green }
        if index == active {
            return failed ? accent : accent.opacity(pulsing ? 0.55 : 1)
        }
        return Theme.surfaceAlt
    }
}

// MARK: - 分享面板

private struct ActivitySheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - 氛围光（画面周边一圈随保护板参数变色）

/// 负载越高越偏红：color 为 nil 时不渲染（联动关闭或保护板未连）
struct AmbientGlowModifier: ViewModifier {
    let cornerRadius: CGFloat
    let color: Color?

    func body(content: Content) -> some View {
        if let color {
            content
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius + 8, style: .continuous)
                        .fill(color.opacity(0.65))
                        .blur(radius: 24)
                        .padding(-12)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(color.opacity(0.85), lineWidth: 2)
                )
        } else {
            content
        }
    }
}
