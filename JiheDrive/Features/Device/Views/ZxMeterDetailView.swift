import SwiftUI

/// zx 计量模块详情页：对齐小程序首页（环形 SOC + 电池信息 + 车型/固件版本 + BMS 绑定信息）。
struct ZxMeterDetailView: View {
    @EnvironmentObject private var ble: DeviceBLEManager
    @ObservedObject var store: ZxMeterStore

    private var connected: Bool { ble.isConnected(.meterZX) }
    private var snap: ZxMeterSnapshot? { store.snapshot }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 8) {
                headerRow
                sourceBar
                heroCard
                batteryGrid
                deviceInfoCard
                if let snap, !snap.bmsName.isEmpty || !snap.bmsMac.isEmpty {
                    bmsBindCard(snap)
                }
                if !store.logs.isEmpty { logCard }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 48)
        }
        .background(Theme.groupedBackground)
        .navigationTitle("zx计量")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.isPolling ? store.stopPolling() : store.startPolling()
                } label: {
                    Image(systemName: store.isPolling ? "pause.circle" : "play.circle")
                }
            }
        }
        .onAppear {
            if connected { store.attach(ble); store.startPolling() }
        }
        .onDisappear {
            store.stopPolling()
            store.deactivate()
        }
    }

    // MARK: - Header / 状态

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(ble.connectedDevice(for: .meterZX)?.displayName ?? "zx计量模块")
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

    private var sourceBar: some View {
        AppleCard(padding: 12) {
            HStack(spacing: 10) {
                Image(systemName: statusIcon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(statusColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusText)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.label)
                    if let error = store.lastError {
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.red)
                    } else {
                        Text(connected ? "每秒轮询电池数据帧" : "连接设备后开始读取电池数据")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                Spacer()
                if connected, snap?.commOnline == true {
                    StatusPill(text: "通讯中", color: Theme.green, pulsing: true)
                } else if connected {
                    StatusPill(text: "未通讯", color: Theme.orange, pulsing: false)
                }
            }
        }
    }

    private var statusIcon: String {
        if store.lastError != nil, connected { return "exclamationmark.triangle.fill" }
        return connected ? "dot.radioworld.left.and.right" : "antenna.radiowaves.left.and.right.slash"
    }

    private var statusColor: Color {
        if store.lastError != nil, connected { return Theme.red }
        return connected ? Theme.green : Theme.secondary
    }

    private var statusText: String {
        if connected {
            return store.lastError == nil ? "计量模块实时数据" : "读取异常"
        }
        return "未连接计量模块"
    }

    // MARK: - Hero

    private var heroCard: some View {
        let soc = snap.flatMap { $0.soc > 0 ? Double($0.soc) : nil }
        return AppleCard(padding: 0) {
            VStack(spacing: 0) {
                ZStack {
                    Circle().stroke(Theme.surfaceAlt, lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: CGFloat(min(1, max(0, (soc ?? 0) / 100))))
                        .stroke(socGradient, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.45), value: soc ?? 0)
                    VStack(spacing: 6) {
                        if let soc {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text("\(Int(soc))")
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
                        Text(connected ? (snap?.isCharging == true ? "充电中" : "未充电状态") : "未连接")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .frame(width: 180, height: 180)
                .padding(.vertical, 22)

                Divider().opacity(0.6)

                HStack(spacing: 0) {
                    infoCell("剩余容量",
                             snap.flatMap { $0.remainCapacity > 0 ? String(format: "%.1f", $0.remainCapacity) : nil },
                             nil, unit: "Ah")
                    sep
                    infoCell("电池串数", snap.flatMap { $0.cellCount > 0 ? "\($0.cellCount)" : nil },
                             snap.flatMap { $0.cellCount > 0 ? "串" : nil })
                    sep
                    infoCell("总容量", snap.flatMap { $0.totalCapacity > 0 ? "\($0.totalCapacity)" : nil },
                             snap.flatMap { $0.totalCapacity > 0 ? "Ah" : nil })
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 8)
            }
        }
    }

    private var socGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: 0x86EFAC), Color(hex: 0x0F9D77)],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var sep: some View {
        Rectangle()
            .fill(Theme.separator.opacity(0.5))
            .frame(width: 1, height: 34)
    }

    private func infoCell(_ label: String, _ value: String?, _ unit: String?, unit fallback: String? = nil) -> some View {
        let finalUnit = unit ?? fallback
        return VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "--")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let finalUnit, value != nil {
                    Text(finalUnit)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 电池信息网格

    private var batteryGrid: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text("电池信息")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.label)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    metric("总电压", snap?.totalVoltage.map { String(format: "%.2f", $0) }, "V")
                    metric("充电电流", snap?.chargeCurrent.map { String(format: "%.1f", $0) }, "A")
                    metric("放电电流", snap?.dischargeCurrent.map { String(format: "%.1f", $0) }, "A")
                    metric("温度", snap.flatMap { $0.temperature != 0 ? "\($0.temperature)" : nil }, "°C")
                    metric("平均单串电压", snap?.avgCellVoltage.map { String(format: "%.3f", $0) }, "V")
                    metric("保护板", snap?.protectionBoard, nil)
                }
            }
        }
    }

    private func metric(_ label: String, _ value: String?, _ unit: String?) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value ?? "--")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(value == nil ? Theme.tertiary : Theme.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit, value != nil {
                    Text(unit)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
        .padding(10)
        .background(Theme.surfaceAlt, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 设备信息 / BMS 绑定

    private var deviceInfoCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("设备信息")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.label)
                row("适配车型", snap.flatMap { $0.carModel.isEmpty ? nil : $0.carModel })
                row("固件版本", snap.flatMap { $0.firmwareVersion.isEmpty ? nil : $0.firmwareVersion })
                row("软件版本", snap.flatMap { $0.softwareVersion.isEmpty ? nil : $0.softwareVersion })
                row("设备 MAC", snap.flatMap { $0.deviceMac.isEmpty ? nil : $0.deviceMac })
                if let snap, !snap.mcHardware.isEmpty {
                    row("主控硬件", snap.mcHardware)
                    row("主控软件", snap.mcSoftware)
                }
            }
        }
    }

    private func bmsBindCard(_ snap: ZxMeterSnapshot) -> some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("已绑定保护板")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.label)
                row("保护板名称", snap.bmsName.isEmpty ? nil : snap.bmsName)
                row("保护板 MAC", snap.bmsMac.isEmpty ? nil : snap.bmsMac)
            }
        }
    }

    private func row(_ label: String, _ value: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
            Spacer(minLength: 8)
            Text(value ?? "--")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(value == nil ? Theme.tertiary : Theme.label)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var logCard: some View {
        AppleCard(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("通信日志")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.label)
                ForEach(Array(store.logs.suffix(12).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
