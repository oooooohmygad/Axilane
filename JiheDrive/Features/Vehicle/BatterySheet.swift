import SwiftUI

/// 电池详情：V2 骨架 + batteryInfo 实时电气。布局对齐极核车辆信息页——大电量、工况格、充电/健康卡片，无本地曲线。
struct BatterySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let vehicle: Vehicle

    @State private var refreshing = false
    @State private var fetchedAt: Date?

    var body: some View {
        SheetShell(
            title: "电池",
            subtitle: vehicle.name,
            onClose: { dismiss() }
        ) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    if model.batteryLoading && !hasData {
                        skeleton
                    } else if !hasData {
                        empty
                    } else {
                        hero
                        if !liveTiles.isEmpty { liveGrid }
                        if charging { chargeCard }
                        if !healthChips.isEmpty { healthCard }
                        if hasUsage { usageCard }
                        if model.batteries.count > 1 { listCard }
                        if let error = model.batteryError, hasData {
                            SoftBanner(text: error, icon: "exclamationmark.triangle", tone: Theme.orange)
                        }
                        footer
                    }
                }
                .padding(.horizontal, Theme.page)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .refreshable { await load(manual: true) }
        }
        .sheetChrome(detents: [.medium, .large])
        .task {
            await load(manual: true)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled else { break }
                await load(manual: false)
            }
        }
    }

    // MARK: - 数据

    private var battery: BatteryInfo? { model.batteriesBelongToSelected ? model.batteries.first : nil }

    private var hasData: Bool {
        battery != nil || vehicle.socKnown || vehicle.soc > 0
    }

    private var soc: Int {
        min(max(battery?.level ?? vehicle.soc, 0), 100)
    }

    private var charging: Bool {
        battery?.isCharging ?? vehicle.isCharging
    }

    private var rangeKm: Int {
        battery?.rangeKm ?? vehicle.rangeKm
    }

    private var volts: Double {
        let v = battery?.voltage ?? 0
        return v > 0 ? v : (vehicle.voltage ?? 0)
    }

    private var amps: Double? { battery?.current }

    private var watts: Double? {
        if let p = battery?.power { return p }
        if let a = amps, volts > 0 { return abs(a) * volts }
        return nil
    }

    private var temp: Double {
        let t = battery?.temperature ?? 0
        return t != 0 ? t : (vehicle.temperature ?? 0)
    }

    private var hasUsage: Bool {
        let today = battery?.powerUseToday ?? 0
        let month = battery?.powerUseMonth ?? 0
        let charge = battery?.powerChargeMonth ?? 0
        let count = battery?.chargeCount ?? 0
        return today > 0.05 || month > 0.05 || charge > 0.05 || count > 0
    }

    private var etaText: String {
        if let raw = battery?.etaFullText, !raw.isEmpty { return raw }
        if let m = battery?.chargeMinutes, m > 0 {
            return "约 " + minutesText(m)
        }
        return ""
    }

    private var statusLabel: String {
        if charging { return "充电中" }
        if battery?.isPulledOut == true { return "电池已拔出" }
        if let text = battery?.stateText, !text.isEmpty { return text }
        return "待机"
    }

    private var updatedText: String? {
        if let remote = battery?.refreshTime, !remote.isEmpty {
            return "更新于 \(remote)"
        }
        guard let fetchedAt else { return nil }
        let s = Int(Date().timeIntervalSince(fetchedAt))
        if s < 60 { return "更新于刚刚 · 停留时每 20 秒同步" }
        let m = s / 60
        if m < 60 { return "更新于 \(m) 分钟前" }
        return "更新于 \(m / 60) 小时前"
    }

    private var heroAccent: Color {
        if charging { return Color(hex: 0x22C55E) }
        if soc <= 15 { return Theme.red }
        if soc <= 30 { return Theme.orange }
        return Theme.brand
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                socRing
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(statusLabel)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(charging ? heroAccent : Theme.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(heroAccent.opacity(charging ? 0.16 : 0.08)))
                        if battery?.isOnline == false {
                            Text("离线")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(rangeKm)")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.label)
                            .monospacedDigit()
                        Text("km")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                    }
                    Text(charging && !etaText.isEmpty ? "充满还需 \(etaText)" : "剩余续航")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.tertiary)
                }
                Spacer(minLength: 0)
            }

            GeometryReader { geo in
                let pct = CGFloat(soc) / 100
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceAlt)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: charging
                                    ? [Color(hex: 0x4ADE80), Color(hex: 0x22C55E)]
                                    : [heroAccent.opacity(0.55), heroAccent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, geo.size.width * pct))
                }
            }
            .frame(height: 8)
        }
        .padding(18)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color.black.opacity(0.06), radius: 16, y: 6)
    }

    private var socRing: some View {
        ZStack {
            Circle()
                .stroke(Theme.surfaceAlt, lineWidth: 8)
            Circle()
                .trim(from: 0, to: CGFloat(soc) / 100)
                .stroke(
                    AngularGradient(colors: [heroAccent.opacity(0.4), heroAccent], center: .center),
                    style: StrokeStyle(lineWidth: 8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(soc)")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.label)
                    .monospacedDigit()
                Text("%")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
            if charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(heroAccent)
                    .offset(y: 34)
            }
        }
        .frame(width: 92, height: 92)
    }

    // MARK: - 工况

    private var liveTiles: [(title: String, value: String, unit: String, icon: String)] {
        var rows: [(String, String, String, String)] = []
        if volts > 0 {
            rows.append(("电压", String(format: "%.1f", volts), "V", "bolt.horizontal"))
        }
        if let a = amps, abs(a) > 0.05 {
            rows.append(("电流", String(format: "%.1f", a), "A", "alternatingcurrent"))
        }
        if let w = watts, abs(w) > 1 {
            rows.append(("功率", "\(Int(w.rounded()))", "W", "bolt.fill"))
        }
        if temp != 0 {
            rows.append(("温度", "\(Int(temp))", "°C", "thermometer.medium"))
        }
        return rows
    }

    private var liveGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(liveTiles, id: \.title) { tile in
                liveTile(tile.title, tile.value, tile.unit, tile.icon)
            }
        }
    }

    private func liveTile(_ title: String, _ value: String, _ unit: String, _ icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(heroAccent)
                .frame(width: 28, height: 28)
                .background(Circle().fill(heroAccent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(value)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.label)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(unit)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 充电 / 健康 / 用电

    private var chargeCard: some View {
        AppleCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 9) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(hex: 0x22C55E))
                        )
                    Text("充电")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer()
                    StatusPill(
                        text: charging ? "进行中" : "已停止",
                        color: charging ? Theme.green : Theme.secondary,
                        pulsing: charging
                    )
                }
                HStack(spacing: 0) {
                    chargeStat(battery?.chargeTimeString.flatMap { $0.isEmpty ? nil : $0 } ?? "—", "已充时长")
                    Rectangle().fill(Theme.separator).frame(width: 1, height: 28)
                    chargeStat(etaText.isEmpty ? "—" : etaText, "预计充满")
                }
            }
        }
    }

    private func chargeStat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var healthCard: some View {
        AppleCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("健康")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.label)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(healthChips, id: \.title) { chip in
                        MetricChip(title: chip.title, value: chip.value, unit: chip.unit, icon: chip.icon, color: chip.color)
                    }
                }
            }
        }
    }

    private var healthChips: [(title: String, value: String, unit: String?, icon: String, color: Color)] {
        var rows: [(String, String, String?, String, Color)] = []
        if let soh = battery?.soh, soh > 0 {
            rows.append(("健康度", String(format: "%.0f", soh), "%", "heart.fill", Theme.green))
        }
        if let score = battery?.score {
            let trimmed = score.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty, trimmed != "0", Int(trimmed) == nil {
                rows.append(("状态评分", trimmed, nil, "star.fill", Theme.orange))
            }
        }
        if let cycles = battery?.cycleCount ?? vehicle.cycleCount, cycles > 0 {
            rows.append(("循环次数", "\(cycles)", "次", "arrow.triangle.2.circlepath", Theme.indigo))
        }
        if let cap = battery?.capacity, cap > 0 {
            rows.append(("额定容量", String(format: "%.1f", cap), "Ah", "battery.100percent", Theme.teal))
        }
        return rows
    }

    private var usageCard: some View {
        AppleCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("用电")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.label)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    if let v = battery?.powerUseToday, v > 0.05 {
                        MetricChip(title: "今日用电", value: String(format: "%.1f", v), unit: "度", icon: "sun.max", color: Theme.orange)
                    }
                    if let v = battery?.powerUseMonth, v > 0.05 {
                        MetricChip(title: "本月用电", value: String(format: "%.1f", v), unit: "度", icon: "calendar", color: Theme.brand)
                    }
                    if let v = battery?.powerChargeMonth, v > 0.05 {
                        MetricChip(title: "本月充电量", value: String(format: "%.1f", v), unit: "度", icon: "bolt.circle", color: Theme.green)
                    }
                    if let n = battery?.chargeCount, n > 0 {
                        MetricChip(title: "本月充电次数", value: "\(n)", unit: "次", icon: "repeat", color: Theme.indigo)
                    }
                }
            }
        }
    }

    private var listCard: some View {
        AppleCard {
            VStack(spacing: 12) {
                CardTitle(text: "电池组", trailing: "共 \(model.batteries.count) 组")
                ForEach(Array(model.batteries.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { HairLine() }
                    HStack {
                        Text(item.name)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.label)
                        Spacer()
                        Text("\(item.level)%")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.secondary)
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if refreshing || model.batteryLoading {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("正在同步云端数据…")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        } else if let stamp = updatedText {
            Text(stamp)
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
        }
    }

    // MARK: - 空 / 骨架

    private var skeleton: some View {
        VStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.surface)
                .frame(height: 140)
                .overlay {
                    HStack(spacing: 16) {
                        Circle().fill(Theme.surfaceAlt).frame(width: 92, height: 92)
                        VStack(alignment: .leading, spacing: 10) {
                            SkeletonBar(width: 72, height: 22, radius: 11)
                            SkeletonBar(width: 120, height: 28, radius: 8)
                        }
                        Spacer()
                    }
                    .padding(18)
                }
            HStack(spacing: 10) {
                SkeletonBar(height: 64, radius: 16)
                SkeletonBar(height: 64, radius: 16)
            }
        }
        .allowsHitTesting(false)
    }

    private var empty: some View {
        AppleCard {
            VStack(spacing: 10) {
                Image(systemName: "battery.0percent")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.top, 8)
                Text(model.batteryError ?? "暂无电池数据")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.label)
                Text("车辆上报后这里会展示电量、续航与电压电流")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await load(manual: true) }
                } label: {
                    Text(refreshing ? "读取中…" : "重新加载")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 132, height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.brand)
                        )
                }
                .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
                .disabled(refreshing)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private func load(manual: Bool) async {
        if manual { refreshing = true }
        await model.loadBattery(vin: vehicle.vinNo, quiet: !manual && hasData)
        fetchedAt = Date()
        if manual { refreshing = false }
    }

    private func minutesText(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) 分钟" }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h) 小时" : "\(h) 小时 \(m) 分"
    }
}
