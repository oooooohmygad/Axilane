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
}

struct MainTabView: View {
    @State private var tab: MainTab = .vehicle
    /// 设备详情页已推入：隐藏 Tab 栏，把边缘手势还给系统返回
    @State private var detailActive = false
    /// 「我的」页挂载开关：车辆/设备/CarPlay 三页由 TabView 缓存（首次进入构建、之后不卸不重载），
    /// 「我的」切走后延迟卸载、切回时重新挂载（积分/资料每次进入都是新的）
    @State private var settingsMounted = false
    @State private var settingsUnloadTask: Task<Void, Never>?

    var body: some View {
        systemTabView
            .environment(\.activeMainTab, tab)
            .onPreferenceChange(DeviceDetailActiveKey.self) { detailActive = $0 }
            .sensoryFeedback(.selection, trigger: tab)
            .onAppear(perform: applyStatusBar)
            .onChange(of: tab) { _, newTab in
                applyStatusBar()
                if newTab == .settings {
                    settingsUnloadTask?.cancel()
                    settingsUnloadTask = nil
                    settingsMounted = true
                } else if settingsMounted {
                    settingsUnloadTask?.cancel()
                    settingsUnloadTask = Task {
                        try? await Task.sleep(nanoseconds: 700_000_000)
                        guard !Task.isCancelled else { return }
                        settingsMounted = false
                    }
                }
            }
    }

    /// 系统 TabView：iOS 26 起自带 Liquid Glass 液态滑动玻璃胶囊（Motexa 同款效果），
    /// 选中玻璃在项与项之间液态流过去、落位切换；iOS 26 以下退化为系统普通 tab。
    /// minimizeBehavior(.never)：滚动时 tab 栏不缩小，与悬浮胶囊布局保持一致。
    @ViewBuilder
    private var systemTabView: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            tabView.tabBarMinimizeBehavior(.never)
        } else {
            tabView
        }
        #else
        tabView
        #endif
    }

    private var tabView: some View {
        TabView(selection: $tab) {
            pageHost(.vehicle)
                .tabItem { Label(MainTab.vehicle.title, systemImage: MainTab.vehicle.icon) }
                .tag(MainTab.vehicle)
            pageHost(.device)
                .tabItem { Label(MainTab.device.title, systemImage: MainTab.device.icon) }
                .tag(MainTab.device)
            pageHost(.mirror)
                .tabItem { Label(MainTab.mirror.title, systemImage: MainTab.mirror.icon) }
                .tag(MainTab.mirror)
            pageHost(.settings)
                .tabItem { Label(MainTab.settings.title, systemImage: MainTab.settings.icon) }
                .tag(MainTab.settings)
        }
    }

    @ViewBuilder
    private func pageHost(_ item: MainTab) -> some View {
        Group {
            switch item {
            case .vehicle: VehicleView()
            case .device: DeviceTabView()
            case .mirror: MirrorView()
            case .settings:
                // 「我的」切走才卸掉（卸载时机见 onChange(of: tab)），其余三页 TabView 缓存常驻
                if settingsMounted {
                    SettingsView()
                } else {
                    Color.clear
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.groupedBackground)
        // 设备详情推入时隐藏系统 tab 栏，把边缘手势还给系统返回
        .toolbar(detailActive ? .hidden : .visible, for: .tabBar)
    }

    /// 车辆页顶部是深色主视觉铺到状态栏，图标文字要白色才看得清；
    /// 其余页是浅色底，用系统默认（浅色模式黑字 / 深色模式白字）。
    private func applyStatusBar() {
        UIApplication.shared.statusBarStyle = (tab == .vehicle) ? .lightContent : .default
    }
}

/// 设备详情推入时由 DeviceTabView 上抛 true：主界面隐藏 Tab 栏
struct DeviceDetailActiveKey: PreferenceKey {
    static var defaultValue: Bool = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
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

