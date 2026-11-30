import SwiftUI

/// 保护板详情页：保护板 / zx 计量 / 蓝宝计量 三种设备共用同一套版式。
/// 数据由 `BatteryPanelData` 归一（见 BatteryPanelData.swift），页面只负责呈现。
/// 计量模块独有的参数与操作收进右上角「更多」弹窗，主页保持和保护板一致的骨架。
struct BMSDetailView: View {
    @EnvironmentObject private var ble: DeviceBLEManager
    var source: BatterySource = .bms

    @ObservedObject private var bmsStore = BMSStore.shared
    @ObservedObject private var zxStore = ZxMeterStore.shared
    @ObservedObject private var blueStore = BlueBabeMeterStore.shared

    @State private var showDiagnostics = false
    @State private var showSettings = false
    @State private var showMore = false
    @State private var peakDiff: Double = 0
    @State private var copyToast = false

    private var panel: BatteryPanelData { BatteryPanelData.make(source: source) }
    private var connected: Bool { panel.connected }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 8) {
                headerRow
                heroCard
                if connected { statusBar }
                if connected { chargeCard }
                metricsGrid
                diffPeakCard
                cellsSection
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 48)
        }
        .background(Theme.groupedBackground)
        .navigationTitle(source.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .onAppear { activate() }
        .onDisappear { deactivate() }
        .onChange(of: panel.voltageDiff) { _, diff in
            if connected, diff > peakDiff { peakDiff = diff }
        }
        .sheet(isPresented: $showDiagnostics) { diagnosticsSheet }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showMore) {
            moreSheet
        }
        .onChange(of: showMore) { _, presented in
            // 弹窗里的「详细参数」页有自己的 attach/deactivate，关掉后要把本页的链路接回来。
            // 等一拍再挂：子页的 onDisappear 是先于这里触发的，立刻接回会被它的 deactivate 冲掉。
            if !presented {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { activate() }
            }
        }
    }

    // MARK: - 生命周期（按数据源挂对应 Store）

    private func activate() {
        switch source {
        case .bms:
            bmsStore.attach(ble)
            bmsStore.startPolling()
        case .zxMeter:
            zxStore.attach(ble)
            zxStore.startPolling()
        case .blueBabe:
            blueStore.attach(ble)
            blueStore.startPolling()
        }
    }

    private func deactivate() {
        switch source {
        case .bms:
            bmsStore.stopPolling()
            bmsStore.deactivate()
        case .zxMeter:
            zxStore.stopPolling()
            zxStore.deactivate()
        case .blueBabe:
            blueStore.stopPolling()
            blueStore.deactivate()
        }
    }

    private var isPolling: Bool {
        switch source {
        case .bms: return bmsStore.isPolling
        case .zxMeter: return zxStore.isPolling
        case .blueBabe: return blueStore.isPolling
        }
    }

    private func togglePolling() {
        switch source {
        case .bms:
            if isPolling { bmsStore.stopPolling() } else { bmsStore.startPolling() }
        case .zxMeter:
            if isPolling { zxStore.stopPolling() } else { zxStore.startPolling() }
        case .blueBabe:
            if isPolling { blueStore.stopPolling() } else { blueStore.startPolling() }
        }
    }

    private var logs: [String] {
        switch source {
        case .bms: return bmsStore.logs
        case .zxMeter: return zxStore.logs
        case .blueBabe: return blueStore.logs
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { togglePolling() } label: {
                Image(systemName: isPolling ? "pause.circle" : "play.circle")
            }
            Button { showDiagnostics = true } label: {
                Image(systemName: "waveform.path.ecg")
            }
            .accessibilityLabel("诊断")
            Button {
                if source.isMeter {
                    showMore = true
                } else {
                    showSettings = true
                }
            } label: {
                Image(systemName: source.isMeter ? "ellipsis.circle" : "gearshape")
            }
            .accessibilityLabel(source.isMeter ? "更多" : "设置")
        }
    }

    private var flowColor: Color {
        guard connected else { return Theme.secondary }
        switch panel.flowLabel {
        case "充电中": return Theme.green
        case "放电中": return Color(hex: 0x0EA5E9)
        case "均衡中": return Theme.orange
        default: return Theme.secondary
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(ble.connectedDevice(for: source.kind)?.displayName ?? source.cardTitle)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.label)
                .lineLimit(1)
            Spacer(minLength: 8)
            StatusPill(
                text: connected ? "已连接" : "未连接",
                color: connected ? Theme.green : Theme.secondary,
                pulsing: connected
            )
        }
    }

    // MARK: - Hero（居中 SOC 环 + 容量/规格）

    private var heroCard: some View {
        AppleCard(padding: 0) {
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .stroke(Theme.surfaceAlt, lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: connected ? CGFloat(min(1, max(0, panel.soc / 100))) : 0)
                        .stroke(flowColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.45), value: panel.soc)

                    VStack(spacing: 6) {
                        if connected {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text("\(Int(panel.soc))")
                                    .font(.system(size: 46, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.label)
                                Text("%")
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(Theme.label)
                            }
                        } else {
                            Text("--")
                                .font(.system(size: 44, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.label)
                        }
                        Text(statusText)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .frame(width: 180, height: 180)
                .padding(.top, 22)
                .padding(.bottom, 22)

                Divider().opacity(0.6)

                HStack(spacing: 0) {
                    infoCell(
                        "容量概览",
                        connected && panel.fullCapacity > 0
                            ? String(format: "%.1f / %.1f", panel.remainCapacity, panel.fullCapacity)
                            : "--",
                        connected && panel.fullCapacity > 0 ? "Ah" : nil
                    )
                    Rectangle()
                        .fill(Theme.separator.opacity(0.5))
                        .frame(width: 1, height: 34)
                    infoCell(
                        "电池规格",
                        connected ? (panel.cellCount > 0 ? "\(panel.typeLabel) / \(panel.cellCount)" : panel.typeLabel) : "--",
                        connected && panel.cellCount > 0 ? "串" : nil
                    )
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 8)
            }
        }
    }

    /// 未连接 → 「未连接」；计量模块的 flowLabel 直接就是状态文案
    private var statusText: String {
        if !connected { return "未连接" }
        return panel.flowLabel
    }

    private func infoCell(_ label: String, _ value: String, _ unit: String?) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit {
                    Text(unit)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 状态条（保护板 = 告警信息；计量 = 运行状态）

    private var alarmEntries: [(text: String, critical: Bool)] {
        panel.alarms.map { ($0, BatteryPanelData.isCriticalAlarm($0)) }
    }

    @ViewBuilder
    private var statusBar: some View {
        if source.isMeter {
            AppleCard(padding: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(flowColor)
                    Text(panel.flowLabel)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(flowColor)
                    Spacer(minLength: 0)
                }
            }
        } else if alarmEntries.isEmpty {
            AppleCard(padding: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.green)
                    Text("电池状态正常")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.green)
                    Spacer()
                }
            }
        } else {
            AppleCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("告警信息")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.label)
                    ForEach(alarmEntries.indices, id: \.self) { index in
                        alarmBar(alarmEntries[index].text, critical: alarmEntries[index].critical)
                    }
                }
            }
        }
    }

    private func alarmBar(_ text: String, critical: Bool) -> some View {
        let color: Color = critical ? Theme.red : Theme.orange
        return HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(color)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - 充电状态卡

    private var chargeCard: some View {
        let charging = panel.flowLabel == "充电中"
        let power = abs(panel.power)
        let estFull: String = {
            guard charging, panel.fullCapacity > 0, panel.fullCapacity > panel.remainCapacity,
                  abs(panel.current) > 0.1 else { return "--" }
            return formatDuration((panel.fullCapacity - panel.remainCapacity) / abs(panel.current))
        }()

        return AppleCard(padding: 14) {
            HStack(spacing: 12) {
                CircleIconBadge(icon: "bolt.fill", color: flowColor, size: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text(charging ? "预计充满" : "电池状态")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                    Text(charging ? estFull : statusText)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(charging ? "充电功率" : "实时功率")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                    Text(connected ? "\(power) W" : "--")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(flowColor)
                }
            }
        }
    }

    private func formatDuration(_ hours: Double) -> String {
        guard hours.isFinite, hours > 0 else { return "--" }
        let totalMinutes = Int((hours * 60).rounded())
        guard totalMinutes > 0 else { return "--" }
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        if h == 0 { return "\(m) 分" }
        if m == 0 { return "\(h) 小时" }
        return "\(h) 小时 \(m) 分"
    }

    // MARK: - 图标指标网格

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            MetricCard(icon: "battery.100", iconColor: Theme.brand, title: "总电压",
                       value: value(panel.totalVoltage, "%.2f"), unit: "V", valueColor: Theme.brand)
            MetricCard(icon: "gauge", iconColor: flowColor, title: "实时电流",
                       value: value(abs(panel.current), "%.1f"), unit: "A", valueColor: flowColor)
            MetricCard(icon: "bolt.fill", iconColor: Color(hex: 0x0EA5E9), title: "实时功率",
                       value: value(Double(abs(panel.power)), "%.0f"), unit: "W", valueColor: Color(hex: 0x0EA5E9))
            MetricCard(icon: "arrow.up.circle.fill", iconColor: Theme.red, title: "最高电压",
                       value: value(panel.highestCell, "%.3f"), unit: "V", valueColor: Theme.red)
            MetricCard(icon: "arrow.down.circle.fill", iconColor: Theme.teal, title: "最低电压",
                       value: value(panel.lowestCell, "%.3f"), unit: "V", valueColor: Theme.teal)
            MetricCard(icon: "waveform.path", iconColor: Theme.orange, title: "实时压差",
                       value: value(panel.voltageDiff, "%.3f"), unit: "V", valueColor: Theme.orange)
            MetricCard(icon: "thermometer", iconColor: Theme.orange, title: "MOS 温度",
                       value: value(Double(panel.mosTemperature), "%.1f"), unit: "℃", valueColor: Theme.orange)
            MetricCard(icon: "thermometer", iconColor: Color(hex: 0xF59E0B), title: "电芯温度",
                       value: panel.cellTemperatures.first.map { String(format: "%.1f", Double($0)) } ?? "--",
                       unit: "℃", valueColor: Color(hex: 0xF59E0B))
            MetricCard(icon: "arrow.2.circlepath", iconColor: Theme.green, title: "循环次数",
                       value: value(Double(panel.cycleCount), "%.0f"), unit: "次", valueColor: Theme.green)
        }
    }

    /// 未连接或为 0 时显示占位，避免计量模块没有的字段冒出 "0.000"
    private func value(_ number: Double, _ format: String) -> String {
        guard connected, number != 0 else { return "--" }
        return String(format: format, number)
    }

    // MARK: - 动态压差峰值

    private var diffPeakCard: some View {
        AppleCard(padding: 12) {
            HStack(spacing: 10) {
                CircleIconBadge(icon: "waveform.path.ecg", color: Theme.orange, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("动态压差峰值")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Text("本次会话历史最大单体压差")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                Text(connected && peakDiff > 0 ? String(format: "%.3f V", peakDiff) : "--")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(hex: 0xF5A623))
            }
        }
    }

    // MARK: - 状态信息（诊断弹窗）

    private var statusCard: some View {
        let flowTint: Color = {
            guard connected else { return Theme.secondary }
            switch panel.flowLabel {
            case "充电中": return Theme.green
            case "放电中": return Color(hex: 0x0EA5E9)
            case "均衡中": return Theme.orange
            default: return Theme.label
            }
        }()
        return AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("状态信息")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.label)
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    StatusTile(icon: "bolt.fill", title: "电池状态",
                               value: connected ? panel.flowLabel : "未连接",
                               valueColor: flowTint)
                    StatusTile(icon: "battery.100.fill", title: "电池类型", value: panel.typeLabel)
                    StatusTile(icon: "square.grid.2x2.fill", title: "电芯串数",
                               value: panel.cellCount > 0 ? "\(panel.cellCount) 串" : "--")
                    StatusTile(icon: "heart.fill", title: "SOH",
                               value: panel.soh > 0 ? "\(panel.soh)%" : "--",
                               valueColor: panel.soh <= 0 ? Theme.label : (panel.soh >= 80 ? Theme.green : Theme.orange))
                    StatusTile(icon: "clock.fill", title: "运行时间",
                               value: panel.runningTime > 0 ? runningTimeText(panel.runningTime) : "--")
                    StatusTile(icon: "arrow.down.circle.fill", title: "放电 MOS",
                               value: panel.dischargeMOS ? "开" : "关",
                               valueColor: panel.dischargeMOS ? Theme.green : Theme.tertiary)
                    StatusTile(icon: "arrow.up.circle.fill", title: "充电 MOS",
                               value: panel.chargeMOS ? "开" : "关",
                               valueColor: panel.chargeMOS ? Theme.green : Theme.tertiary)
                    StatusTile(icon: "arrow.left.arrow.right", title: "均衡",
                               value: panel.balancing ? "均衡中" : "关闭",
                               valueColor: panel.balancing ? Theme.orange : Theme.tertiary)
                }
            }
        }
    }

    private func runningTimeText(_ seconds: UInt32) -> String {
        let minutes = Int(seconds) / 60
        if minutes < 1 { return "<1 分钟" }
        if minutes < 60 { return "\(minutes) 分钟" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest > 0 ? "\(hours) 小时 \(rest) 分" : "\(hours) 小时"
        }
        return "\(hours / 24) 天 \(hours % 24) 小时"
    }

    // MARK: - 单体电压（摘要 + 4 列网格）

    private var cellsSection: some View {
        let cells = panel.cellVoltages
        let hi = cells.max() ?? 0
        let lo = cells.min() ?? 0
        let avg = cells.isEmpty ? 0 : cells.reduce(0, +) / Double(cells.count)
        return AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("单体电压")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer()
                    Text(connected ? "\(cells.count)串" : "—")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }

                if connected, !cells.isEmpty {
                    HStack(spacing: 8) {
                        cellSummary("最高", String(format: "%.3f", hi), Theme.red)
                        cellSummary("最低", String(format: "%.3f", lo), Theme.teal)
                        cellSummary("平均", String(format: "%.3f", avg), Theme.brand)
                        cellSummary("压差", String(format: "%.3f", hi - lo), Theme.orange)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(cells.indices, id: \.self) { index in
                            cellChip(number: index + 1, value: cells[index], hi: hi, lo: lo)
                        }
                    }
                } else {
                    Text(cellsPlaceholder)
                        .font(Theme.footnote)
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
    }

    private var cellsPlaceholder: String {
        if !connected { return "连接设备后显示单体电压" }
        if source.supportsCells { return "等待保护板单体数据…" }
        return "该计量模块不上报逐串电压，仅提供最高/最低/压差"
    }

    private func cellSummary(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }

    private func cellChip(number: Int, value: Double, hi: Double, lo: Double) -> some View {
        let isMax = hi != lo && abs(value - hi) < 0.0005
        let isMin = hi != lo && abs(value - lo) < 0.0005
        let accent: Color = isMax ? Theme.red : isMin ? Theme.teal : Theme.label
        return VStack(alignment: .leading, spacing: 6) {
            Text("#\(number)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(format: "%.3f", value))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("V")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    (isMax || isMin) ? accent.opacity(0.5) : Theme.separator.opacity(0.6),
                    lineWidth: 1
                )
        )
    }

    // MARK: - 诊断弹窗（带复制）

    private var diagnosticsSheet: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if connected { statusCard }

                    AppleCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            ConnectionBannerTile(
                                connected: connected,
                                deviceName: ble.connectedDevice(for: source.kind)?.displayName ?? ""
                            )
                            LazyVGrid(
                                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                                spacing: 8
                            ) {
                                StatusTile(icon: "puzzlepiece.fill", title: "协议",
                                           value: source.isMeter ? source.cardTitle : bmsStore.brand.title)
                                StatusTile(icon: "timer", title: "轮询",
                                           value: isPolling ? "进行中" : "已暂停",
                                           valueColor: isPolling ? Theme.green : Theme.secondary)
                                if !source.isMeter {
                                    StatusTile(icon: "dot.radiowaves.left.and.right", title: "通道状态",
                                               value: bmsStore.channelStatus,
                                               valueColor: channelOK ? Theme.green : Theme.orange)
                                    StatusTile(icon: "timer", title: "轮询间隔",
                                               value: String(format: "%.1f 秒", bmsStore.pollInterval))
                                }
                            }
                        }
                    }

                    LogPanel(title: "通信日志", logs: logs)

                    Button {
                        copyToPasteboard(logs.joined(separator: "\n"), fallback: "暂无日志")
                    } label: {
                        Label("复制通信日志", systemImage: "doc.on.doc")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .foregroundStyle(Theme.brand)
                            .background(Theme.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
                    }
                    .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))

                    if !panel.rawHex.isEmpty {
                        AppleCard(padding: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("原始数据")
                                    .font(Theme.headline)
                                    .foregroundStyle(Theme.label)
                                Text(panel.rawHex)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Theme.groupedBackground)
            .navigationTitle("诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showDiagnostics = false } }
            }
            .overlay(alignment: .bottom) {
                if copyToast {
                    Text("已复制到剪贴板")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Theme.label.opacity(0.85), in: Capsule())
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: copyToast)
        }
    }

    private var channelOK: Bool {
        bmsStore.channelStatus.contains("正常") || bmsStore.channelStatus.contains("可用")
    }

    private func copyToPasteboard(_ text: String, fallback: String) {
        UIPasteboard.general.string = text.isEmpty ? fallback : text
        copyToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            copyToast = false
        }
    }

    // MARK: - 「更多」弹窗（计量模块：参数 + 专属操作入口）

    private var moreSheet: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    AppleCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("模块参数")
                                .font(Theme.headline)
                                .foregroundStyle(Theme.label)
                            ForEach(panel.extras.indices, id: \.self) { index in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(panel.extras[index].0)
                                        .font(.system(size: 13))
                                        .foregroundStyle(Theme.secondary)
                                    Spacer(minLength: 8)
                                    Text(panel.extras[index].1)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Theme.label)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                            if panel.extras.isEmpty {
                                Text(connected ? "等待模块上报参数…" : "连接模块后显示参数")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.tertiary)
                            }
                        }
                    }

                    NavigationLink {
                        meterDetailDestination
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .foregroundStyle(Theme.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("计量模块详细参数与操作")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.label)
                                Text("校准、清零、能量记录、原始表数据")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.tertiary)
                        }
                        .padding(14)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                    }
                    .buttonStyle(PressableStyle(scale: 0.98, brightness: 0))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Theme.groupedBackground)
            .navigationTitle("更多")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showMore = false } }
            }
        }
    }

    @ViewBuilder
    private var meterDetailDestination: some View {
        switch source {
        case .zxMeter: ZxMeterDetailView(store: zxStore)
        case .blueBabe: BlueBabeMeterDetailView(store: blueStore)
        case .bms: EmptyView()
        }
    }

    // MARK: - 设置弹窗（保护板：轮询间隔 / 通道）

    private var settingsSheet: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    AppleCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("轮询间隔")
                                .font(Theme.headline)
                                .foregroundStyle(Theme.label)
                            Picker("轮询间隔", selection: $bmsStore.pollInterval) {
                                Text("0.5 秒").tag(TimeInterval(0.5))
                                Text("1 秒").tag(TimeInterval(1))
                                Text("2 秒").tag(TimeInterval(2))
                                Text("3 秒").tag(TimeInterval(3))
                                Text("5 秒").tag(TimeInterval(5))
                            }
                            .pickerStyle(.segmented)
                            Text("间隔越小数据越实时，耗电也越快。改完立即生效，下次进入详情页沿用。")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if bmsStore.brand == .ant {
                        AppleCard(padding: 14) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("通信通道")
                                    .font(Theme.headline)
                                    .foregroundStyle(Theme.label)
                                Picker("通信通道", selection: Binding(
                                    get: { bmsStore.channel },
                                    set: { newValue in
                                        Task { try? await ble.selectBMSChannel(newValue) }
                                    }
                                )) {
                                    ForEach(BMSChannel.allCases) { channel in
                                        Text(channel.title).tag(channel)
                                    }
                                }
                                .pickerStyle(.menu)
                                HStack {
                                    StatusPill(
                                        text: bmsStore.channelStatus,
                                        color: channelOK ? .green : .orange
                                    )
                                    Spacer()
                                    Button {
                                        Task { await bmsStore.diagnoseChannels() }
                                    } label: {
                                        Label("通道检测", systemImage: "waveform.path.ecg")
                                            .font(Theme.footnote)
                                    }
                                    .buttonStyle(PressableStyle(scale: 0.96, brightness: 0))
                                }
                            }
                        }
                    }

                    Text("彦阳保护板固定使用 FFE1/FFE2 通道，无需通道诊断。")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.tertiary)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Theme.groupedBackground)
            .navigationTitle("保护板设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showSettings = false } }
            }
        }
    }
}
