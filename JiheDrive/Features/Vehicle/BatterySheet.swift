import SwiftUI

/// 电池详情：深色电量主视觉 + 工况/健康分栏，无 SOC 曲线。
struct BatterySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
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
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(heroAccent)
                        .frame(width: 7, height: 7)
                    Text(statusLabel)
                        .font(.system(size: 12, weight: .bold))
                    if battery?.isOnline == false {
                        Text("· 离线")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.14)))
                Spacer(minLength: 0)
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(hex: 0xBBF7D0))
                }
            }

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text("\(soc)")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                Text("%")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .padding(.bottom, 8)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(rangeKm)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    Text(charging && !etaText.isEmpty ? "充满 \(etaText)" : "km 续航")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
            }

            batteryGlyph
        }
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: charging
                            ? [Color(hex: 0x14532D), Color(hex: 0x166534), Color(hex: 0x052E16)]
                            : [Color(hex: 0x0F172A), Color(hex: 0x1E293B), Color(hex: 0x0B1220)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay(alignment: .topTrailing) {
            Circle()
                .fill(heroAccent.opacity(0.28))
                .frame(width: 160, height: 160)
                .blur(radius: 46)
                .offset(x: 40, y: -50)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: heroAccent.opacity(0.28), radius: 24, y: 10)
    }

    private var batteryGlyph: some View {
        HStack(spacing: 6) {
            GeometryReader { geo in
                let pct = CGFloat(soc) / 100
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.12))
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: charging
                                    ? [Color(hex: 0x86EFAC), Color(hex: 0x22C55E)]
                                    : [heroAccent.opacity(0.75), heroAccent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(10, (geo.size.width - 4) * pct))
                        .padding(2)
                }
            }
            .frame(height: 22)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.white.opacity(0.35))
                .frame(width: 4, height: 10)
        }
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
        HStack(spacing: 0) {
            ForEach(Array(liveTiles.enumerated()), id: \.element.title) { index, tile in
                if index > 0 {
                    Rectangle()
                        .fill(Theme.separator.opacity(0.7))
                        .frame(width: 1, height: 36)
                }
                VStack(spacing: 4) {
                    Text(tile.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.tertiary)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(tile.value)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.label)
                            .monospacedDigit()
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text(tile.unit)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - 充电 / 健康 / 用电

    private var chargeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("充电中", systemImage: "bolt.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(colorScheme == .dark ? Color(hex: 0xBBF7D0) : Color(hex: 0x166534))
                Spacer()
                if !etaText.isEmpty {
                    Text("还需 \(etaText)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(colorScheme == .dark ? Color(hex: 0x86EFAC) : Color(hex: 0x15803D))
                }
            }
            HStack(spacing: 0) {
                chargeStat(battery?.chargeTimeString.flatMap { $0.isEmpty ? nil : $0 } ?? "—", "已充时长")
                Rectangle().fill(Color(hex: 0x86EFAC).opacity(0.7)).frame(width: 1, height: 28)
                chargeStat(etaText.isEmpty ? "—" : etaText, "预计充满")
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: 0x14532D).opacity(0.55) : Color(hex: 0xECFDF3))
        )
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
        VStack(alignment: .leading, spacing: 4) {
            Text("健康")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(healthChips.enumerated()), id: \.element.title) { index, chip in
                    if index > 0 { HairLine() }
                    HStack {
                        Image(systemName: chip.icon)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(chip.color)
                            .frame(width: 22)
                        Text(chip.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.label)
                        Spacer()
                        Text(chip.unit.map { "\(chip.value) \($0)" } ?? chip.value)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.secondary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 16)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
        VStack(alignment: .leading, spacing: 4) {
            Text("用电")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                if let v = battery?.powerUseToday, v > 0.05 {
                    usageRow("今日用电", String(format: "%.1f 度", v))
                }
                if let v = battery?.powerUseMonth, v > 0.05 {
                    HairLine()
                    usageRow("本月用电", String(format: "%.1f 度", v))
                }
                if let v = battery?.powerChargeMonth, v > 0.05 {
                    HairLine()
                    usageRow("本月充电量", String(format: "%.1f 度", v))
                }
                if let n = battery?.chargeCount, n > 0 {
                    HairLine()
                    usageRow("本月充电次数", "\(n) 次")
                }
            }
            .padding(.horizontal, 16)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func usageRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.label)
            Spacer()
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 12)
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
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(hex: 0x0F172A).opacity(0.85))
                .frame(height: 188)
            SkeletonBar(height: 64, radius: 22)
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
