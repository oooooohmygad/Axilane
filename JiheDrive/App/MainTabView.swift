import SwiftUI
import UIKit

enum MainTab: String, CaseIterable, Identifiable {
    case vehicle
    case device
    case mirror
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vehicle: return "车辆"
        case .device: return "设备"
        case .mirror: return "CarPlay"
        case .settings: return "我的"
        }
    }

    /// 仅使用系统确认存在的 SF Symbol；`bluetooth` / `carplay.fill` 无效会导致空白图标。
    /// mirror 用投屏图标（airplayvideo，SF Symbols 1 起存在，无 fill 变体）
    var icon: String {
        switch self {
        case .vehicle: return "bolt.car"
        case .device: return "antenna.radiowaves.left.and.right"
        case .mirror: return "airplayvideo"
        case .settings: return "person"
        }
    }

    var activeIcon: String {
        switch self {
        case .vehicle: return "bolt.car.fill"
        case .device: return "antenna.radiowaves.left.and.right"
        case .mirror: return "airplayvideo"
        case .settings: return "person.fill"
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var appearance: AppearanceStore
    @State private var tab: MainTab = .vehicle

    var body: some View {
        TabView(selection: $tab) {
            pageContent(.vehicle)
                .tag(MainTab.vehicle)
                .tabItem { tabLabel(.vehicle) }

            pageContent(.device)
                .tag(MainTab.device)
                .tabItem { tabLabel(.device) }

            pageContent(.mirror)
                .tag(MainTab.mirror)
                .tabItem { tabLabel(.mirror) }

            pageContent(.settings)
                .tag(MainTab.settings)
                .tabItem { tabLabel(.settings) }
        }
        .background(Theme.groupedBackground.ignoresSafeArea())
        .environment(\.activeMainTab, tab)
        .animation(nil, value: appearance.resolvedScheme)
        .sensoryFeedback(.selection, trigger: tab)
        .onAppear(perform: applyStatusBar)
        .onChange(of: tab) { _, newTab in
            applyStatusBar()
            MainThreadHangMonitor.note("切Tab→\(newTab.title)")
        }
    }

    @ViewBuilder
    private func pageContent(_ item: MainTab) -> some View {
        switch item {
        case .vehicle: VehicleView()
        case .device: DeviceTabView()
        case .mirror: MirrorView()
        case .settings: SettingsView()
        }
    }

    @ViewBuilder
    private func tabLabel(_ item: MainTab) -> some View {
        let selected = tab == item
        Label(item.title, systemImage: selected ? item.activeIcon : item.icon)
    }

    /// 车辆页顶部是深色主视觉铺到状态栏，图标文字要白色才看得清；
    /// 其余页是浅色底，用系统默认（浅色模式黑字 / 深色模式白字）。
    private func applyStatusBar() {
        UIApplication.shared.statusBarStyle = (tab == .vehicle) ? .lightContent : .default
    }
}

private struct ActiveMainTabKey: EnvironmentKey {
    static let defaultValue: MainTab = .vehicle
}

extension EnvironmentValues {
    var activeMainTab: MainTab {
        get { self[ActiveMainTabKey.self] }
        set { self[ActiveMainTabKey.self] = newValue }
    }
}

extension Motion {
    /// 保留旧名给别处，避免编译炸
    static let liqid: Animation = Motion.spring
}
