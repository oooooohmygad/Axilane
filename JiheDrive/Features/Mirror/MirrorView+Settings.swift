import SwiftUI

/// MirrorView 的设置/日志弹层拆分：CarPlay 设置（Wi-Fi 预设·画面参数·输出·叠画）、
/// 运行日志、扫码回填。仅本文件使用，成员保持 private；共享状态在主文件声明
/// （internal），见 MirrorView.swift 顶部注释。
extension MirrorView {


    private var qrScanSheet: some View {
        // 2× 焦距扫码：识别到 Wi-Fi 立即回调（内部自动关相机），这里回填并关闭
        WiFiQRScannerView(
            onResult: { ssid, password in
                store.wifiSSID = ssid
                store.wifiPassword = password
                store.commitWiFi()
                wifiSaved = true
                controller.appendLog("已从二维码回填 Wi-Fi「\(ssid)」")
                showQRScan = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    wifiSaved = false
                }
            },
            onCancel: { showQRScan = false }
        )
    }


    // MARK: - 运行日志弹窗（完整列表 + 导出 / 清空 / 复制）

    var logsSheet: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    // 调试模式开关：默认关（不写盘、零磁盘 I/O）；排障导出前打开。
                    // 全局开关在「我的」右上角瓢虫图标，这里做同步入口
                    Toggle("调试模式（写日志文件）", isOn: Binding(
                        get: { debugMode.isEnabled },
                        set: { debugMode.isEnabled = $0 }
                    ))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.label)
                    .tint(Theme.brand)
                    .onChange(of: debugMode.isEnabled) { _, on in
                        MirrorLogStore.append(on ? "调试模式已开启，日志开始落盘"
                                                : "调试模式已关闭，日志停止落盘")
                    }
                    Text("关闭时不写日志文件，页面仍显示内存里的最近 200 条；需要导出排查问题时先打开。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 16) {
                        Button {
                            if let url = MirrorLogStore.exportFile() {
                                SystemSheetPresenter.share([url])
                            }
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

    /// 设置弹窗：无分区小标题，顺序 = Wi-Fi 预设 → 画面 → 输出 → 叠画。
    var settingsSheet: some View {
        SheetShell(
            title: "CarPlay 设置",
            onClose: { showSettings = false }
        ) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    wifiSetupCard
                    displayConfigCard
                    outputSettingsCard
                    bmsOverlaySettingsCard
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
        .sheet(isPresented: $showQRScan) {
            qrScanSheet
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }    }

    /// 画面参数卡：分辨率 / 帧率 / 外观 / 图标大小。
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

                chipRow("画面比例", tint: Theme.indigo,
                        items: CPDisplayConfig.AspectRatio.allCases.map(\.rawValue),
                        currentIndex: CPDisplayConfig.AspectRatio.allCases
                            .firstIndex(of: CPDisplayConfig.aspect) ?? 0) { index in
                    CPDisplayConfig.aspect = CPDisplayConfig.AspectRatio.allCases[index]
                    displayNeedsRestart = true
                }
                Text("当前输出 \(CPDisplayConfig.width) × \(CPDisplayConfig.height) px · 仪表比例投极核满屏无黑边")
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

                Toggle(isOn: $autoPiPOnBackground) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("返回后台自动画中画")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.label)
                        Text("投屏中切到桌面或其他 App 时自动弹出画中画悬浮窗")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.brand)
                .onChange(of: autoPiPOnBackground) { _, value in
                    CPDisplayConfig.autoPiPOnBackground = value
                    controller.syncAutoPictureInPicturePolicy()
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

                // 实时预览：深色"车机画面" mock，叠画可拖拽放置（位置与投屏画面同步）
                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(red: 0.07, green: 0.10, blue: 0.15))
                        if bmsOverlayEnabled {
                            BMSDraggableOverlay(
                                size: bmsOverlaySize,
                                fields: bmsOverlayFields,
                                realtime: overlaySource.previewRealtime,
                                connected: overlaySource.previewConnected,
                                canvas: geo.size,
                                compactChrome: true,
                                backgroundOpacity: bmsOverlayOpacity,
                                onCustomPlace: { bmsOverlayCustom = true }
                            )
                        } else {
                            Text("未叠加 · 画面保持纯净 CarPlay")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.4))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }.clipped()
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )

                if bmsOverlayEnabled {
                    // 位置：一行四个角标按钮（手动拖拽放置时全部不选中，显示自定义态）
                    HStack(spacing: 8) {
                        ForEach(BMSOverlayConfig.Position.allCases) { pos in
                            let selected = !bmsOverlayCustom && bmsOverlayPosition == pos
                            Button {
                                bmsOverlayPosition = pos
                                BMSOverlayConfig.position = pos
                                bmsOverlayCustom = false
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: pos.icon)
                                        .font(.system(size: 15, weight: .semibold))
                                    Text(pos.title)
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(selected ? Color.white : Theme.label)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? Theme.green : Theme.surfaceAlt)
                                )
                            }
                            .buttonStyle(PressableStyle(scale: 0.96, brightness: 0))
                        }
                    }

                    // 背景透明度（投到仪表时叠画挡画面的程度，实时可调）
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("背景透明度")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.secondary)
                            Spacer()
                            Text("\(Int(bmsOverlayOpacity * 100))%")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Theme.secondary)
                        }
                        Slider(value: $bmsOverlayOpacity, in: 0.15...0.95) { editing in
                            guard !editing else { return }
                            BMSOverlayConfig.overlayOpacity = bmsOverlayOpacity
                            refreshBMSOverlayBurnIn()
                        }
                        .tint(Theme.green)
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

                    if !overlaySource.previewConnected {
                        HStack(spacing: 8) {
                            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                                .foregroundStyle(Theme.orange)
                            Text("尚未连接保护板或计量模块：预览为占位数据，连接后自动刷新。")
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

                // 息屏开关：关掉后投屏中允许自动锁屏（锁屏存活靠音频保活 + 画中画）
                Toggle("投屏时保持屏幕常亮", isOn: $keepScreenOn)
                    .font(Theme.footnote.weight(.semibold))
                    .foregroundStyle(Theme.label)
                    .tint(Theme.brand)
                    .onChange(of: keepScreenOn) { _, value in
                        CPMirrorController.keepScreenOn = value
                        if controller.phase.isRunning {
                            UIApplication.shared.isIdleTimerDisabled = value
                        }
                    }
                if !keepScreenOn {
                    Text("已关闭常亮：投屏中可自动锁屏，锁屏后靠画中画/音频保活维持会话。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondary)
                }

                if !store.castToZeeho {
                    Text("关闭时只在本机出画面；仪表 IP、车型与裁剪在开启后显示。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondary)
                }

                if store.castToZeeho {
                    // 输出参数固定为极核默认：1024×480 · 25FPS · 自动码率（2.5M×fps/25）· Baseline，
                    // 不提供调节入口（仪表只吃这套规格，高帧率/高码率档没有意义）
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
                Toggle(isOn: $store.autoStartOnWiFi) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("连上此 Wi-Fi 自动投屏")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.label)
                        Text("App 开着时，检测到已保存的网络就自动启动 CarPlay（含仪表投屏开关状态）")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.brand)
                .onChange(of: store.autoStartOnWiFi) { _, _ in store.commitAutoStartOnWiFi() }

                Text("保存后下次启动自动带出；加入仪表热点请在系统设置完成。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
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

    /// 名称与密码是否都已持久化（名称在 UserDefaults，密码按 SSID 存钥匙串）
    private var hasRememberedWiFi: Bool {
        !store.resolvedSSID.isEmpty
            && UserDefaults.standard.string(forKey: "cp.wifi.ssid") == store.resolvedSSID
            && (store.rememberedPassword || MirrorStore.savedPassword(for: store.resolvedSSID) != nil)
    }
}
