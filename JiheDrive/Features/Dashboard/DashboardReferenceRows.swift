import SwiftUI

/// Reference layout: one grouped surface, compact rows, separators; never a metric grid.
struct DashboardReferenceGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(BentoTokens.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) { content }
                .background(BentoTokens.surface, in: RoundedRectangle(cornerRadius: BentoTokens.cardRadius))
        }
    }
}

struct DashboardReferenceRow<Trailing: View>: View {
    let title: String
    let subtitle: String
    let symbol: String
    let accent: BentoAccent
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 12) {
            BentoIconBadge(symbol: symbol, accent: accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(BentoTokens.text)
                Text(subtitle).font(.caption).foregroundStyle(BentoTokens.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 5)
            trailing
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(minHeight: 60)
    }
}

struct DashboardRowDivider: View {
    var body: some View { Divider().padding(.leading, 66) }
}

struct DashboardBatteryReferenceRow: View {
    @State private var sample: DashboardBatterySample?
    @State private var details = false
    @Environment(\.activeMainTab) private var tab
    @Environment(\.scenePhase) private var scene
    private var label: String {
        guard let sample else { return "蓝牙 BMS/计量：未连接或无有效数据" }
        let soc = sample.socPercent.map { String(format: "%.0f%%", $0) } ?? "—"
        let voltage = sample.voltageV.map { String(format: "%.1f V", $0) } ?? "—"
        return "\(sample.source.rawValue) · \(soc) · \(voltage)"
    }
    var body: some View {
        Button { details = true } label: {
            DashboardReferenceRow(title: "电量与电压", subtitle: label, symbol: "battery.75percent", accent: .lime) {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(BentoTokens.secondary)
            }
        }.buttonStyle(.plain)
        .task(id: tab == .mirror && scene == .active) {
            guard tab == .mirror, scene == .active else { sample = nil; return }
            while !Task.isCancelled {
                sample = DashboardTelemetryAdapter.battery()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .sheet(isPresented: $details) {
            NavigationStack {
                ScrollView { DashboardBatteryStatusCard().padding(BentoTokens.pageInset) }
                    .background(BentoTokens.canvas)
                    .navigationTitle("电量与电压").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { details = false } } }
            }
        }
    }
}

#if canImport(NinebotDashCore)
struct DashboardNavigationReferenceRow: View {
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: {
            DashboardReferenceRow(title: "高德骑行导航", subtitle: "目的地搜索 · 骑行路线规划", symbol: "location.north.line.fill", accent: .lime) {
                Text("去哪儿").font(.caption.weight(.semibold)).padding(8)
                    .background(BentoTokens.elevated, in: Capsule()).foregroundStyle(BentoTokens.actionInk)
            }
        }.buttonStyle(.plain)
        .sheet(isPresented: $showing) { DashboardNavigationSheet() }
    }
}
#endif
