import SwiftUI
#if AXILANE_FULL_RUNTIME
import AxilaneInstrumentRuntime
#endif

/// 设备 Tab 入口：未连接先展示设备列表与连接弹窗，连接后按设备类型进入各自专属详情页。
/// 详情推入时上抛 DeviceDetailActiveKey，主界面隐藏悬浮 Tab 栏（二级页面形态）。
struct DeviceTabView: View {
    @EnvironmentObject private var appearance: AppearanceStore
    @Environment(\.activeMainTab) private var activeMainTab

    @StateObject private var ble = DeviceBLEManager.shared
    @ObservedObject private var bmsStore = BMSStore.shared
    @StateObject private var headlightStore = MotorStore()
    @StateObject private var chargerStore = ChargerStore()
    @StateObject private var dianjingStore = DianjingStore()
    @StateObject private var lampStore = LampStore()
    @ObservedObject private var dashcamStore = DashcamStore.shared
    @ObservedObject private var debugMode = DebugModeStore.shared
    @ObservedObject private var blueBabeStore = BlueBabeMeterStore.shared
    @ObservedObject private var zxStore = ZxMeterStore.shared
    @ObservedObject private var dlStore = DLMeterStore.shared

    @State private var showScan = false
    @State private var showBLELogs = false
    @State private var showClearAllConfirm = false
    @State private var showDeviceSettings = false
    /// Axilane 智能云盒：开启后展示设备号，录入接口尚未开放。
    /// Preserve existing preference keys so upgrades retain the user’s settings.
    @AppStorage("device.rideCloudBox.enabled") private var axilaneCloudBoxEnabled = false
    @AppStorage("device.rideCloudBox.deviceNo") private var axilaneCloudBoxDeviceNo = ""
    @State private var scanFilter: DeviceKind?
    /// 点「上次连接」名称进扫描页时，带上记忆名称：扫到即连
    @State private var scanAutoConnectName: String?
    /// 从单条「计量模块」入口进扫描页：只显示两类计量设备
    @State private var scanMeterGroupOnly = false
    @State private var path = NavigationPath()
    #if AXILANE_FULL_RUNTIME
    @EnvironmentObject private var instrumentRuntime: SharedInstrumentDeviceRuntime
    @State private var showInstrumentBatterySettings = false
    private enum InstrumentDeviceRoute: Hashable { case controller, controllerScan }
    #endif

    var body: some View {
        devicePage
            .environmentObject(ble)
    }

    /// 页面骨架：导航 + 列表（拆开写，整块 body 曾把类型检查拖到超时）
    private var devicePage: some View {
        NavigationStack(path: $path) {
            deviceScroll
                .navigationDestination(for: DeviceKind.self) { kind in
                    detailView(for: kind)
                }
                #if AXILANE_FULL_RUNTIME
                .navigationDestination(for: InstrumentDeviceRoute.self) { route in
                    if let session = instrumentRuntime.session {
                        AxilaneControllerDeviceDetail(session: session, scanOnEntry: route == .controllerScan)
                    }
                }
                #endif
        }
        .onChange(of: activeMainTab) { _, tab in
            if tab == .device {
                syncListPolling()
            } else {
                // 多类同时连接：离开设备页只停扫描，保持已连接设备的轮询；
                // 记录仪实时画面停掉（RTSP 常驻吃电，回详情页再开）
                ble.stopScan()
                dashcamStore.stopLive()
            }
        }
        .onChange(of: ble.powerState) { _, state in
            if state == .poweredOn { ble.autoConnectSavedDevice() }
        }
        .onAppear {
            ble.autoConnectSavedDevice()
            syncListPolling()
        }
        .onChange(of: ble.connectedDevices) { _, _ in
            syncListPolling()
        }
        .onChange(of: path) { _, newPath in
            if newPath.isEmpty { syncListPolling() }
        }
    }

    /// 列表容器 + 背景/偏好/弹窗
    private var deviceScroll: some View {
        ScrollView(showsIndicators: false) {
            deviceList
        }
        .background(Theme.groupedBackground)
        .preference(key: DeviceDetailActiveKey.self, value: !path.isEmpty)
        #if AXILANE_FULL_RUNTIME
        .sheet(isPresented: $showInstrumentBatterySettings) {
            if let session = instrumentRuntime.session { AxilaneBatteryDeviceSettings(session: session) }
        }
        #endif
        .animation(nil, value: appearance.resolvedScheme)
        .modifier(DeviceSheets(
            showScan: $showScan,
            scanFilter: scanFilter,
            scanAutoConnectName: scanAutoConnectName,
            scanMeterGroupOnly: scanMeterGroupOnly,
            onOpenCompatibleBattery: compatibleBatteryScanAction,
            onOpenController: controllerScanAction,
            onConnectedKind: { kind in path.append(kind) },
            showBLELogs: $showBLELogs,
            bleLogSheet: { AnyView(bleLogSheet) },
            showDeviceSettings: $showDeviceSettings,
            deviceSettingsSheet: { AnyView(deviceSettingsSheet) },
            showClearAllConfirm: $showClearAllConfirm,
            onClearAll: { clearAllBleCaches() }
        ))
    }

    private var deviceList: some View {
        VStack(spacing: 12) {
            deviceHeader
                .staggerIn(0)

            // zx / 蓝宝两个计量模块合并成一张「计量模块」卡
            ForEach(mainKinds.indices, id: \.self) { index in
                deviceListCard(mainKinds[index])
                    .staggerIn(index + 1)
            }
            #if AXILANE_FULL_RUNTIME
            TimelineView(.periodic(from: .now, by: 1)) { context in
                meterGroupCard(now: context.date)
            }
            .staggerIn(mainKinds.count + 1)
            #else
            meterGroupCard()
                .staggerIn(mainKinds.count + 1)
            #endif
            #if AXILANE_FULL_RUNTIME
            controllerDeviceCard
                .staggerIn(mainKinds.count + 2)
            #endif

            if let error = ble.lastError {
                Text(error)
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, Theme.page)
        .padding(.top, 4)
        .padding(.bottom, 118)
    }

    // Open the existing native battery settings only after the host scanner sheet closes.
    private var compatibleBatteryScanAction: (() -> Void)? {
        #if AXILANE_FULL_RUNTIME
        return {
            instrumentRuntime.ensureSession()
            showInstrumentBatterySettings = true
        }
        #else
        return nil
        #endif
    }

    private var controllerScanAction: (() -> Void)? {
        #if AXILANE_FULL_RUNTIME
        return {
            instrumentRuntime.ensureSession()
            path.append(InstrumentDeviceRoute.controllerScan)
        }
        #else
        return nil
        #endif
    }

    /// 设备页的四个弹层：单独成 Modifier，避免整条 sheet 链一起参与 body 的类型推导
    private struct DeviceSheets: ViewModifier {
        @Binding var showScan: Bool
        let scanFilter: DeviceKind?
        let scanAutoConnectName: String?
        let scanMeterGroupOnly: Bool
        let onOpenCompatibleBattery: (() -> Void)?
        @State private var openCompatibleBatteryAfterScan = false
        let onOpenController: (() -> Void)?
        @State private var openControllerAfterScan = false
        let onConnectedKind: (DeviceKind) -> Void
        @Binding var showBLELogs: Bool
        let bleLogSheet: () -> AnyView
        @Binding var showDeviceSettings: Bool
        let deviceSettingsSheet: () -> AnyView
        @Binding var showClearAllConfirm: Bool
        let onClearAll: () -> Void

        func body(content: Content) -> some View {
            content
                .sheet(isPresented: $showScan, onDismiss: {
                    if openControllerAfterScan {
                        openControllerAfterScan = false
                        onOpenController?()
                    } else if openCompatibleBatteryAfterScan {
                        openCompatibleBatteryAfterScan = false
                        onOpenCompatibleBattery?()
                    }
                }) {
                    DeviceScanSheet(
                        filter: scanFilter,
                        onConnected: { device in
                            // 先收 sheet，等退场动画结束后再 push 详情页。
                            // 连接成功回调发生在 sheet 还在屏上时，此刻 path.append
                            // 会在 iOS 17.0-17.2 把 NavigationStack 的推送机制卡死：
                            // 之后整页（行/工具栏图标/二级页）点了没反应，底栏因为
                            // 在栈外不受影响，切 app 场景重激活偶尔恢复——正是
                            // 「设备页点不进去、重复切 app 才行」的根因。
                            showScan = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                onConnectedKind(device.kind)
                            }
                        },
                        autoConnectName: scanAutoConnectName,
                        meterGroupOnly: scanMeterGroupOnly,
                        onOpenCompatibleBattery: onOpenCompatibleBattery == nil ? nil : {
                            openCompatibleBatteryAfterScan = true
                            showScan = false
                        },
                        onOpenController: onOpenController == nil ? nil : {
                            openControllerAfterScan = true
                            showScan = false
                        }
                    )
                }
                .sheet(isPresented: $showBLELogs) { bleLogSheet() }
                .sheet(isPresented: $showDeviceSettings) { deviceSettingsSheet() }
                .confirmationDialog(
                    "清除全部蓝牙缓存并断开？",
                    isPresented: $showClearAllConfirm,
                    titleVisibility: .visible
                ) {
                    Button("清除缓存并断开", role: .destructive) { onClearAll() }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("将断开全部已连接设备、忘记连接记忆，并清空扫描列表与通信日志，下次启动不再自动回连。")
                }
        }
    }

    /// 设备页标题行（拆出来降类型检查负担：整块 body 曾把编译器拖到超时）
    private var deviceHeader: some View {
        LargeTitle("设备") {
            HStack(spacing: 8) {
                circleButton(icon: "magnifyingglass", label: "扫描设备") {
                    requestScan(filter: nil)
                }
                circleButton(icon: "gearshape", label: "设备设置") {
                    showDeviceSettings = true
                }
                if debugMode.isEnabled {
                    circleButton(icon: "doc.text.magnifyingglass", label: "蓝牙日志") {
                        showBLELogs = true
                    }
                }
                if ble.isConnected {
                    // 清除全部蓝牙缓存并断开：忘记连接记忆 + 清空扫描/日志，
                    // 下次启动不自动回连（危险操作，先确认）
                    circleButton(icon: "trash", label: "清除缓存并断开", tint: Theme.red) {
                        showClearAllConfirm = true
                    }
                }
            }
        }
    }

    /// 主列表里除两类计量模块外的设备（计量模块合并成单条入口）
    private var mainKinds: [DeviceKind] {
        DeviceKind.allCases.filter { !DeviceKind.meterKinds.contains($0) }
    }

    /// 已连接的每一类各自跑自己的 Store（多类可同时轮询）。
    private func syncListPolling() {
        let kinds = Set(ble.connectedDevices.keys)
        if kinds.isEmpty {
            pauseStores()
            return
        }

        if kinds.contains(.bms) {
            bmsStore.attach(ble)
            bmsStore.startPolling()
        } else {
            bmsStore.stopPolling()
            bmsStore.deactivate()
        }

        if kinds.contains(.shilanLight) {
            headlightStore.attach(ble, handlerKey: "headlight")
            if !headlightStore.paramsLoaded { headlightStore.loadParams() }
        } else {
            headlightStore.deactivate()
        }

        if kinds.contains(.charger) {
            chargerStore.attach(ble)
            chargerStore.startPolling()
        } else {
            chargerStore.deactivate()
        }

        if kinds.contains(.dianjingMeter) {
            dianjingStore.attach(ble)
            dianjingStore.startPolling()
        } else {
            dianjingStore.deactivate()
        }

        if kinds.contains(.lamp) {
            lampStore.attach(ble)
        } else {
            lampStore.deactivate()
        }

        if kinds.contains(.meterBlueBabe) {
            blueBabeStore.attach(ble)
            blueBabeStore.startPolling()
        } else {
            blueBabeStore.deactivate()
        }

        if kinds.contains(.meterZX) {
            zxStore.attach(ble)
            zxStore.startPolling()
        } else {
            zxStore.deactivate()
        }

        if kinds.contains(.meterDL) {
            dlStore.attach(ble)
            dlStore.startPolling()
        } else {
            dlStore.deactivate()
        }
    }

    /// 停掉全部 Store 的轮询与回调（连接状态不动）；回到设备页由 syncListPolling 恢复
    private func pauseStores() {
        bmsStore.stopPolling()
        headlightStore.deactivate()
        chargerStore.deactivate()
        dianjingStore.deactivate()
        lampStore.deactivate()
        blueBabeStore.stopPolling()
        zxStore.stopPolling()
        dlStore.stopPolling()
    }

    /// 清除全部蓝牙缓存并断开：BLE 记忆/扫描/日志 + 各设备 Store 缓存
    private func clearAllBleCaches() {
        #if AXILANE_FULL_RUNTIME
        instrumentRuntime.session?.forgetController()
        instrumentRuntime.session?.forgetBattery()
        #endif
        ble.disconnectAndClearAll()
        bmsStore.clearCache()
        headlightStore.clearCache()
        chargerStore.clearCache()
        dianjingStore.clearCache()
        lampStore.clearCache()
        blueBabeStore.clearCache()
        zxStore.clearCache()
        dlStore.clearCache()
        syncListPolling()
    }

    /// 标题右侧圆形图标按钮（扫描 / 日志 / 断开）
    private func circleButton(icon: String, label: String, tint: Color = BentoTokens.actionInk, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(Theme.surfaceAlt, in: Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.92, brightness: 0))
        .accessibilityLabel(label)
    }

    /// 行车记录仪定制图标：机身 + 镜头 + 顶部支架（替代通用摄像机符号）
    private func dashcamGlyph(color: Color) -> some View {
        ZStack {
            // 顶部支架：横条 + 连接颈
            Rectangle().fill(color).frame(width: 12, height: 2.5).offset(y: -11)
            Rectangle().fill(color).frame(width: 3, height: 4).offset(y: -8.2)
            // 机身
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(color)
                .frame(width: 26, height: 15)
            // 镜头（镂空感：白圈 + 色芯）
            Circle().fill(Color.white.opacity(0.92)).frame(width: 9.5, height: 9.5)
            Circle().fill(color).frame(width: 4.5, height: 4.5)
        }
        .frame(width: 24, height: 24)
    }

    /// 计量模块单条入口：zx / 蓝宝不分别列出，连接成功后按广播名自动识别并进对应详情
    private func meterGroupCard(now: Date = Date()) -> some View {
        let meterKinds: [DeviceKind] = [.meterZX, .meterBlueBabe, .meterDL]
        let connectedKind = meterKinds.first { ble.isConnected($0) }
        let connectedDevice = connectedKind.flatMap { ble.connectedDevice(for: $0) }
        let remembered = meterKinds.compactMap { DeviceBLEManager.savedConnections()[$0]?.name }
            .first { !$0.isEmpty }
        #if AXILANE_FULL_RUNTIME
        let native = nativeBatterySession(forMeter: true)
        #endif
        let subtitle: String = {
            if let connectedDevice { return connectedDevice.displayName }
            #if AXILANE_FULL_RUNTIME
            if let native { return native.nativeBatteryName.isEmpty ? native.nativeBatteryProtocol : native.nativeBatteryName }
            #endif
            if let remembered { return "上次连接：\(remembered)" }
            return "XDWL / BlueBabe / 达锂 · 连接后自动识别"
        }()
        return AppleCard(padding: 14, onTap: {
            if let connectedKind {
                path.append(connectedKind)
            } else {
                #if AXILANE_FULL_RUNTIME
                if let session = instrumentRuntime.session,
                   (session.nativeBatteryActive || session.nativeBatteryConnected), session.nativeBatteryIsMeter {
                    showInstrumentBatterySettings = true
                    return
                }
                #endif
                requestScan(filter: nil, autoConnectName: remembered, meterGroupOnly: true)
            }
        }) {
            VStack(spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "gauge")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(BentoTokens.coloredInk)
                    .frame(width: 46, height: 46)
                    .background(BentoAccent.sage.fill, in: RoundedRectangle(cornerRadius: BentoTokens.controlRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("计量模块")
                            .font(Theme.headline)
                            .foregroundStyle(Theme.label)
                        if connectedKind != nil {
                            StatusPill(text: "已连接", color: Theme.green, pulsing: true)
                        }
                        #if AXILANE_FULL_RUNTIME
                        if connectedKind == nil, let native {
                            nativeBatteryStatusPill(native)
                        }
                        #endif
                    }
                    Text(subtitle)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                #if AXILANE_FULL_RUNTIME
                if connectedKind == nil, let native {
                    nativeBatteryDisconnectButton(native, title: "计量模块")
                }
                #endif
                Image(systemName: connectedKind == nil && !hasNativeBattery(forMeter: true) ? "magnifyingglass" : "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
            #if AXILANE_FULL_RUNTIME
            if connectedKind == nil, let native, native.nativeBatteryConnected {
                nativeBatterySummary(native, now: now)
            }
            Divider()
            instrumentBatterySettingsLink(forMeter: true)
            #endif
            }
        }
        .accessibilityLabel("计量模块")
    }

    #if AXILANE_FULL_RUNTIME
    private var controllerDeviceCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let session = instrumentRuntime.session
            let connected = session?.controllerConnected == true
            let active = session?.controllerActive == true
            let remembered = session?.controllerName ?? AxilaneInstrumentSession.savedControllerName
            let readings = session?.controllerReadings(now: context.date)
            AppleCard(padding: 14, onTap: {
                instrumentRuntime.ensureSession()
                path.append(InstrumentDeviceRoute.controller)
            }) {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: DeviceKind.controllerIcon)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(BentoTokens.coloredInk)
                            .frame(width: 46, height: 46)
                            .background(BentoAccent.lavender.fill, in: RoundedRectangle(cornerRadius: BentoTokens.controlRadius, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("控制器").font(Theme.headline).foregroundStyle(Theme.label)
                                if connected { StatusPill(text: "已连接", color: Theme.green, pulsing: true) }
                                else if active { StatusPill(text: "连接中", color: Theme.orange, pulsing: true) }
                            }
                            Text(connected ? (remembered.isEmpty ? (session?.controllerProtocol ?? "控制器") : remembered) : (remembered.isEmpty ? "远驱 / 凌博 / 速牛 / SPD / AUSI / APT" : "上次连接：\(remembered)"))
                                .font(Theme.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if active {
                            Button { session?.disconnectController() } label: {
                                Image(systemName: "xmark.circle").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.secondary)
                            }
                            .buttonStyle(PressableStyle(scale: 0.9, brightness: 0))
                            .accessibilityLabel("断开控制器")
                        }
                        Image(systemName: connected ? "chevron.right" : "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.tertiary)
                    }
                    if connected {
                        HStack(spacing: 8) {
                            summaryTile(value: readings?.speed.map { String(format: "%.1f", $0) } ?? "--", unit: "km/h", label: "车速", color: Theme.brand)
                            summaryTile(value: readings?.voltage.map { String(format: "%.1f", $0) } ?? "--", unit: "V", label: "电压", color: Theme.brand)
                            summaryTile(value: readings?.current.map { String(format: "%.1f", $0) } ?? "--", unit: "A", label: "电流", color: Theme.teal)
                            summaryTile(value: readings?.power.map { String(format: "%.0f", $0) } ?? "--", unit: "W", label: "功率", color: Theme.orange)
                        }
                    }
                }
            }
            .accessibilityLabel("控制器")
        }
    }

    private func nativeBatterySession(forMeter: Bool) -> AxilaneInstrumentSession? {
        guard let session = instrumentRuntime.session,
              session.nativeBatteryActive || session.nativeBatteryConnected,
              session.nativeBatteryIsMeter == forMeter else { return nil }
        return session
    }

    private func nativeBatteryStatusPill(_ session: AxilaneInstrumentSession) -> some View {
        StatusPill(text: session.nativeBatteryConnected ? "已连接" : "连接中",
                   color: session.nativeBatteryConnected ? Theme.green : Theme.orange, pulsing: true)
    }

    private func nativeBatteryDisconnectButton(_ session: AxilaneInstrumentSession, title: String) -> some View {
        Button { session.disconnectBattery() } label: {
            Image(systemName: "xmark.circle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.secondary)
        }
        .buttonStyle(PressableStyle(scale: 0.9, brightness: 0))
        .accessibilityLabel("断开\(title)")
    }

    private func nativeBatterySummary(_ session: AxilaneInstrumentSession, now: Date) -> some View {
        let readings = session.nativeBatteryReadings(now: now)
        func format(_ value: Double?, _ pattern: String) -> String {
            guard let value, value.isFinite else { return "--" }
            return String(format: pattern, value)
        }
        return HStack(spacing: 8) {
            summaryTile(value: readings?.soc.map { String($0) } ?? "--", unit: "%", label: "电量", color: Theme.green)
            summaryTile(value: format(readings?.voltage, "%.1f"), unit: "V", label: "电压", color: Theme.brand)
            summaryTile(value: format(readings?.current.map { abs($0) }, "%.1f"), unit: "A", label: "电流", color: Theme.teal)
            summaryTile(value: format(readings?.power.map { abs($0) }, "%.0f"), unit: "W", label: "功率", color: Theme.orange)
        }
    }

    private func instrumentBatterySettingsLink(forMeter: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let session = instrumentRuntime.session
            let active = session?.nativeBatteryActive == true && session?.nativeBatteryIsMeter == forMeter
            Button {
                instrumentRuntime.ensureSession()
                showInstrumentBatterySettings = true
            } label: {
                HStack {
                    Label("电量来源设置", systemImage: "slider.horizontal.3")
                        .font(Theme.caption.weight(.semibold))
                    Spacer()
                    if active, let session {
                        Text(session.nativeBatteryProtocol + " · " + session.nativeBatteryStatus)
                            .font(.caption2).lineLimit(1)
                    } else {
                        Text("兼容协议 · 小哈 · 电压估算").font(.caption2)
                    }
                    Image(systemName: "chevron.right").font(.caption2)
                }
                .foregroundStyle(Theme.secondary)
            }
            .buttonStyle(.plain)
            .padding(.vertical, 6)
        }
    }
    #endif

    /// 灯具在卡片上显示产品名，蓝牙广播名留给详情页副标题。
    private func deviceFacingName(_ device: BLEDevice?) -> String {
        guard let device else { return "" }
        if device.kind == .lamp, let product = LampCatalog.productName(for: device.name), !product.isEmpty {
            return product
        }
        return device.displayName
    }

    private func rememberedFacingName(_ name: String, kind: DeviceKind) -> String {
        if kind == .lamp, let product = LampCatalog.productName(for: name), !product.isEmpty {
            return product
        }
        return name
    }

    // Phone icon treatment only; keep original DeviceKind classification and scanning logic.
    private func bentoDeviceAccent(_ kind: DeviceKind) -> BentoAccent {
        switch kind {
        case .bms: return .lime
        case .shilanLight: return .sky
        case .charger: return .amber
        case .dianjingMeter: return .lavender
        case .lamp: return .amber
        case .dashcam: return .pink
        case .meterZX, .meterBlueBabe, .meterDL: return .sage
        }
    }

    @ViewBuilder
    private func deviceListCard(_ kind: DeviceKind) -> some View {
        #if AXILANE_FULL_RUNTIME
        if kind == .bms {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                deviceCard(kind, now: context.date)
            }
        } else {
            deviceCard(kind)
        }
        #else
        deviceCard(kind)
        #endif
    }

    private func hasNativeBattery(forMeter: Bool) -> Bool {
        #if AXILANE_FULL_RUNTIME
        return nativeBatterySession(forMeter: forMeter) != nil
        #else
        return false
        #endif
    }

    private func deviceCard(_ kind: DeviceKind, now: Date = Date()) -> some View {
        // 记录仪走 WiFi 直连（DashcamStore），其余按蓝牙连接状态
        let connected = kind == .dashcam ? dashcamStore.isConnected : ble.isConnected(kind)
        let device = kind == .dashcam ? nil : ble.connectedDevice(for: kind)
        let savedName = DeviceBLEManager.savedConnections()[kind]?.name
        let rememberedName = savedName?.isEmpty == true ? nil : savedName
        let accent = BentoTokens.actionInk
        #if AXILANE_FULL_RUNTIME
        let native = kind == .bms ? nativeBatterySession(forMeter: false) : nil
        #endif
        let subtitle: String = {
            if connected { return device.map(deviceFacingName) ?? kind.detail }
            #if AXILANE_FULL_RUNTIME
            if let native { return native.nativeBatteryName.isEmpty ? native.nativeBatteryProtocol : native.nativeBatteryName }
            #endif
            return rememberedName.map { "上次连接：\(rememberedFacingName($0, kind: kind))" } ?? kind.detail
        }()
        return AppleCard(padding: 14, onTap: {
            if kind == .dashcam {
                // 不进蓝牙扫描，也不自动探测。进详情后由用户点一键连接。
                path.append(kind)
                return
            }
            if connected {
                path.append(kind)
            } else {
                #if AXILANE_FULL_RUNTIME
                if kind == .bms, let session = instrumentRuntime.session,
                   (session.nativeBatteryActive || session.nativeBatteryConnected), !session.nativeBatteryIsMeter {
                    showInstrumentBatterySettings = true
                    return
                }
                #endif
                // 有记忆名称就带进扫描页，扫到同名设备直接连（点睛/灯具默认不自动回连，靠这里手动触发）
                requestScan(filter: kind, autoConnectName: rememberedName)
            }
        }) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: BentoTokens.controlRadius, style: .continuous)
                            .fill(bentoDeviceAccent(kind).fill)
                        if kind == .dashcam {
                            dashcamGlyph(color: BentoTokens.coloredInk)
                        } else {
                            Image(systemName: kind.icon)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(BentoTokens.coloredInk)
                        }
                    }
                    .frame(width: 46, height: 46)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(kind.title)
                                .font(Theme.headline)
                                .foregroundStyle(Theme.label)
                            if connected {
                                StatusPill(text: "已连接", color: Theme.green, pulsing: true)
                            }
                            #if AXILANE_FULL_RUNTIME
                            if !connected, let native {
                                nativeBatteryStatusPill(native)
                            }
                            #endif
                        }
                        Text(subtitle)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                    if connected && kind != .dashcam {
                        // 只断这一类，其它已连接设备保持（记录仪在详情页内断开）
                        Button {
                            ble.disconnect(kind)
                        } label: {
                            Image(systemName: "xmark.circle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                        }
                        .buttonStyle(PressableStyle(scale: 0.9, brightness: 0))
                        .accessibilityLabel("断开\(kind.title)")
                    }
                    #if AXILANE_FULL_RUNTIME
                    if !connected, let native {
                        nativeBatteryDisconnectButton(native, title: kind.title)
                    }
                    #endif
                    let hasDetail = connected || kind == .dashcam || (kind == .bms && hasNativeBattery(forMeter: false))
                    Image(systemName: hasDetail ? "chevron.right" : "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(hasDetail ? Theme.tertiary : accent)
                }

                if connected {
                    deviceSummary(kind)
                }
                #if AXILANE_FULL_RUNTIME
                if kind == .bms {
                    if !connected, let native, native.nativeBatteryConnected {
                        nativeBatterySummary(native, now: now)
                    }
                    Divider()
                    instrumentBatterySettingsLink(forMeter: false)
                }
                #endif
            }
        }
    }

    /// 连接后的实时摘要格（值大字 + 标签小字）
    private func deviceSummary(_ kind: DeviceKind) -> some View {
        switch kind {
        case .bms:
            let isHuangjin = ble.connectedDevice(for: .bms)?.bmsBrand == .huangjin
            let rt = isHuangjin ? bmsStore.freshHuangjinRealtime : bmsStore.realtime
            let missing = isHuangjin && rt == nil
            let soc = rt?.soc ?? 0
            return AnyView(HStack(spacing: 8) {
                summaryTile(value: missing ? "--" : "\(soc)", unit: "%", label: "电量", color: Theme.green)
                summaryTile(value: missing ? "--" : String(format: "%.1f", rt?.totalVoltage ?? 0), unit: "V", label: "电压", color: Theme.brand)
                summaryTile(value: missing ? "--" : String(format: "%.1f", abs(rt?.current ?? 0)), unit: "A", label: "电流", color: Color(hex: 0x0EA5E9))
                summaryTile(value: missing ? "--" : "\(rt.map { abs($0.power) } ?? 0)", unit: "W", label: "功率", color: Theme.orange)
            })
        case .shilanLight:
            // 已存记忆：显示记忆预设，点击直接下发移动（不进详情页）；未存：显示当前角度
            let saved = HeadlightMemory.load()
            if saved.isEmpty {
                let p = headlightStore.params
                return AnyView(HStack(spacing: 8) {
                    summaryTile(value: "\(p.absolutePercent)", unit: "%", label: "当前高度", color: Theme.teal)
                    summaryTile(value: "\(p.targetPercent)", unit: "%", label: "目标", color: Theme.orange)
                    summaryTile(value: "\(p.minPercent)–\(p.maxPercent)", unit: "%", label: "限位", color: Theme.label)
                    summaryTile(value: headlightStore.busy ? "运行" : "空闲", unit: "", label: "电机", color: headlightStore.busy ? Theme.orange : Theme.green)
                })
            }
            return AnyView(HStack(spacing: 8) {
                ForEach(saved.prefix(4)) { item in
                    summaryTile(value: "\(item.percent)", unit: "%", label: item.name, color: Theme.teal)
                        .onTapGesture { triggerHeadlightMemory(item.percent) }
                }
            })
        case .charger:
            // 连接即轮询实时帧；未解析出结构化字段时显示通道状态
            let rt = chargerStore.realtime
            return AnyView(HStack(spacing: 8) {
                summaryTile(value: rt?.parsed == true ? String(format: "%.1f", rt?.voltage ?? 0) : "--", unit: "V", label: "电池电压", color: Theme.green)
                summaryTile(value: rt?.parsed == true ? String(format: "%.1f", rt?.chargerCurrent ?? 0) : "--", unit: "A", label: "输出电流", color: Theme.brand)
                summaryTile(value: rt?.parsed == true ? "\(abs(rt?.power ?? 0))" : "--", unit: "W", label: "功率", color: Theme.orange)
                summaryTile(value: rt?.parsed == true ? "运行" : "等待", unit: "", label: "实时帧", color: rt?.parsed == true ? Theme.green : Theme.secondary)
            })
        case .dianjingMeter:
            // 实时配置摘要：显示模式（单显/轮切）· 表盘颜色/模式 · 轮换速度 · 背光亮度
            // 寄存器 7 语义 1=轮切 / 2=单屏（与 DianjingStore.isAutoStyleRotating 一致）
            let rotating = dianjingStore.autoStyleState == 1
            let mode = rotating ? "轮切" : "单显"
            let theme = dianjingThemeTitle(dianjingStore.dialStyle)
            let rotation = dianjingStore.autoStyleTime > 0 ? "\(dianjingStore.autoStyleTime)s" : "--"
            let backlightIndex = max(0, min(2, dianjingStore.backlight - 1))
            return AnyView(HStack(spacing: 8) {
                summaryTile(value: mode, unit: "", label: "显示模式",
                            color: rotating ? Theme.teal : Theme.brand)
                summaryTile(value: dianjingStore.dialStyle.isEmpty ? "--" : dianjingStore.dialStyle,
                            unit: "", label: theme.isEmpty ? "颜色/模式" : theme, color: .indigo)
                summaryTile(value: rotation, unit: "", label: "轮换速度",
                            color: rotating ? Theme.green : Theme.secondary)
                summaryTile(value: ["低", "中", "高"][backlightIndex], unit: "", label: "背光亮度",
                            color: Theme.orange)
            })
        case .lamp:
            // 灯具：显示目录识别产品与模式库数量，点击卡片进详情调节（通道对用户无意义，不展示）
            return AnyView(HStack(spacing: 8) {
                summaryTile(value: lampStore.catalogProductName ?? "通用 RGB", unit: "", label: "产品", color: Theme.brand)
                summaryTile(value: "\(lampStore.libraryModes.count)", unit: "个", label: "模式库", color: Theme.teal)
            })
        case .dashcam:
            // 记录仪：电量 / 录像状态 / 实时画面帧率 / 直连地址
            return AnyView(HStack(spacing: 8) {
                summaryTile(value: dashcamStore.battery.map { "\($0)" } ?? "--", unit: "%", label: "电量", color: Theme.green)
                summaryTile(value: dashcamStore.recording ? "录像中" : "待机", unit: "", label: "状态",
                            color: dashcamStore.recording ? Theme.red : Theme.secondary)
                summaryTile(value: dashcamStore.liveActive ? String(format: "%.0f", dashcamStore.liveFPS) : "--",
                            unit: dashcamStore.liveActive ? "fps" : "", label: "实时画面",
                            color: dashcamStore.liveActive ? Theme.brand : Theme.secondary)
                summaryTile(value: dashcamStore.host.isEmpty ? "--" : dashcamStore.host, unit: "", label: "地址", color: Theme.secondary)
            })
        case .meterZX:
            let snap = zxStore.snapshot
            return AnyView(HStack(spacing: 8) {
                summaryTile(value: snap.flatMap { $0.soc > 0 ? "\($0.soc)" : nil } ?? "--", unit: "%", label: "电量", color: Color(hex: 0x2BD1A0))
                summaryTile(value: snap.flatMap { $0.totalVoltage > 0 ? String(format: "%.1f", $0.totalVoltage) : nil } ?? "--", unit: "V", label: "电压", color: Theme.brand)
                summaryTile(value: snap.flatMap { $0.dischargeCurrent > 0 ? String(format: "%.1f", $0.dischargeCurrent) : nil } ?? "--", unit: "A", label: "放电电流", color: .orange)
                summaryTile(value: snap.flatMap { $0.carModel.isEmpty ? nil : $0.carModel } ?? "--", unit: "", label: "车型", color: Theme.secondary)
            })
        case .meterBlueBabe:
            let t1 = blueBabeStore.table1
            return AnyView(HStack(spacing: 8) {
                summaryTile(value: t1?.meterSOC.map { String(format: "%.0f", $0) } ?? "--", unit: "%", label: "电量", color: Color(hex: 0xF2730C))
                summaryTile(value: t1?.totalVoltage.map { String(format: "%.1f", $0) } ?? "--", unit: "V", label: "电压", color: Theme.brand)
                summaryTile(value: t1?.totalCurrent.map { String(format: "%.1f", $0) } ?? "--", unit: "A", label: "电流", color: Color(hex: 0x0EA5E9))
                summaryTile(value: t1?.batteryStatus ?? "--", unit: "", label: "状态", color: Theme.secondary)
            })
        case .meterDL:
            let snap = dlStore.snapshot
            return AnyView(HStack(spacing: 8) {
                summaryTile(value: snap?.soc.map { String(format: "%.0f", $0) } ?? "--", unit: "%", label: "电量", color: Color(hex: 0x3B82F6))
                summaryTile(value: snap?.totalVoltage.map { String(format: "%.1f", $0) } ?? "--", unit: "V", label: "电压", color: Theme.brand)
                summaryTile(value: snap?.current.map { String(format: "%.1f", $0) } ?? "--", unit: "A", label: "电流", color: Color(hex: 0x0EA5E9))
                summaryTile(value: snap?.statusText ?? "--", unit: "", label: "状态", color: Theme.secondary)
            })
        }
    }

    private func fmt1(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.1f", value)
    }

    /// 点睛表盘样式 ID → 主题名（对齐 DianjingDetailView.styleGroups 分组）
    private func dianjingThemeTitle(_ style: String) -> String {
        let table = ["A01": "样式1", "A02": "样式2", "A03": "样式3", "A04": "样式4",
                     "B01": "单体电压", "B02": "电池信息", "B03": "电池健康",
                     "C01": "里程", "D01": "温度", "E01": "胎压"]
        let id = style.uppercased()
        for (key, title) in table where id.contains(key) { return title }
        return ""
    }

    /// 列表记忆格点击：已连接石栏设备时直接下发移动，不进详情页；
    /// 参数未读时先读参数再动；未连接则不动（点击卡片本体才扫描/进详情）
    private func triggerHeadlightMemory(_ percent: Int) {
        guard ble.isConnected(.shilanLight) else { return }
        if !headlightStore.paramsLoaded {
            headlightStore.attach(ble, handlerKey: "headlight")
            headlightStore.loadParams()
            // 参数读到后自动走到记忆位（loadParams 成功后由详情/列表共用 store 触发）
            Task {
                for _ in 0..<10 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    if headlightStore.paramsLoaded {
                        headlightStore.moveTo(percent: Double(percent))
                        return
                    }
                }
            }
            return
        }
        headlightStore.moveTo(percent: Double(percent))
    }

    private func summaryTile(value: String, unit: String, label: String, color: Color) -> some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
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
        .padding(.vertical, 8)
        .background(Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 交互

    private func requestScan(filter: DeviceKind?, autoConnectName: String? = nil, meterGroupOnly: Bool = false) {
        scanFilter = filter
        scanAutoConnectName = autoConnectName
        scanMeterGroupOnly = meterGroupOnly
        showScan = true
    }

    /// 设备设置：云盒绑定 + 记忆管理（按类型忘记）+ 自动回连开关 + 扫描筛选说明
    private var deviceSettingsSheet: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    axilaneCloudBoxCard

                    // 自动回连开关
                    AppleCard(padding: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("启动时自动回连")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Theme.label)
                                Text("打开 App 后自动连接各类上次的设备（蓝牙开启且在范围内时）")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { DeviceBLEManager.autoReconnectEnabled },
                                set: { DeviceBLEManager.autoReconnectEnabled = $0 }
                            ))
                            .labelsHidden()
                            .tint(BentoTokens.accentFill)
                        }
                    }

                    // 记忆列表（按类型）
                    AppleCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("连接记忆")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Theme.label)
                            let saved = DeviceBLEManager.savedConnections()
                            if saved.isEmpty {
                                Text("暂无记忆。连接过设备后会按类型记住，下次启动自动回连。")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.secondary)
                            } else {
                                ForEach(DeviceKind.allCases) { kind in
                                    if let entry = saved[kind] {
                                        HStack(spacing: 10) {
                                            Image(systemName: kind.icon)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(kind.accent)
                                                .frame(width: 26)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(kind.title)
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(Theme.label)
                                                Text(entry.name)
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundStyle(Theme.secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer(minLength: 8)
                                            if ble.isConnected(kind) {
                                                StatusPill(text: "使用中", color: Theme.green, pulsing: false)
                                            }
                                            Button {
                                                ble.removeSavedConnection(kind: kind)
                                            } label: {
                                                Text("忘记")
                                                    .font(.system(size: 12, weight: .bold))
                                                    .foregroundStyle(Theme.red)
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 6)
                                                    .background(Theme.red.opacity(0.10), in: Capsule())
                                            }
                                            .buttonStyle(PressableStyle(scale: 0.93, brightness: 0))
                                        }
                                        .padding(.vertical, 3)
                                    }
                                }
                            }
                        }
                    }

                    // 扫描筛选说明
                    AppleCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("按类型扫描")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Theme.label)
                            Text("点某类设备卡片只扫描该类型；点右上角「扫描设备」扫全部类型，扫描页内也可随时切换类型筛选。")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Theme.groupedBackground)
            .navigationTitle("设备设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showDeviceSettings = false }
                }
            }
        }
    }

    /// 绑定 Axilane 智能云盒。开关打开后露出设备号，输入框暂不可用。
    private var axilaneCloudBoxCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("绑定 Axilane 智能云盒")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.label)
                        Text("已连接的设备将支持 4G 远程数据监测以及调试")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: $axilaneCloudBoxEnabled)
                        .labelsHidden()
                        .tint(BentoTokens.accentFill)
                }

                if axilaneCloudBoxEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("设备号")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                        TextField("请输入设备号", text: $axilaneCloudBoxDeviceNo)
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundStyle(Theme.label)
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(
                                Theme.surfaceAlt,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .disabled(true)
                        Text("设备号录入即将开放")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiary)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: axilaneCloudBoxEnabled)
        }
    }

    private var bleLogSheet: some View {
        NavigationStack {
            ScrollView {
                if ble.logs.isEmpty {
                    Text("暂无通信记录")
                        .font(Theme.footnote)
                        .foregroundStyle(Theme.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Theme.page)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            UIPasteboard.general.string = ble.logs.joined(separator: "\n")
                        } label: {
                            Label("复制全部日志", systemImage: "doc.on.doc")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.bottom, 4)

                        ForEach(ble.logs.indices, id: \.self) { index in
                            Text(ble.logs[index])
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(Theme.page)
                }
            }
            .background(Theme.groupedBackground)
            .navigationTitle("蓝牙日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清空") { ble.clearLogs() }
                        .disabled(ble.logs.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showBLELogs = false } }
            }
        }
    }

    @ViewBuilder
    private func detailView(for kind: DeviceKind) -> some View {
        switch kind {
        // 保护板与两类计量模块共用同一个「保护板详情页」（见 BatteryPanelData.swift），
        // 计量专属参数/操作收在该页右上角「更多」里
        case .bms: BMSDetailView(source: .bms)
        case .shilanLight: HeadlightDetailView(store: headlightStore)
        case .charger: ChargerDetailView(store: chargerStore)
        case .dianjingMeter: DianjingDetailView(store: dianjingStore)
        case .lamp: LampDetailView(store: lampStore)
        case .dashcam: DashcamDetailView(store: dashcamStore)
        case .meterZX: BMSDetailView(source: .zxMeter)
        case .meterBlueBabe: BMSDetailView(source: .blueBabe)
        case .meterDL: BMSDetailView(source: .dlMeter)
        }
    }
}
