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
    /// 设备详情页已推入：隐藏 Tab 栏，把边缘手势还给系统返回
    @State private var detailActive = false
    /// 「我的」页挂载开关：车辆/设备/CarPlay 三页常驻（3D·主题视频·BLE·投屏不卸不重载），
    /// 「我的」切走后延迟卸载、切回时重新挂载（积分/资料每次进入都是新的）
    @State private var settingsMounted = false
    @State private var settingsUnloadTask: Task<Void, Never>?
    /// 手指横滑时的跟手偏移；松手后清空，页面和玻璃一起落到目标项。
    @State private var pageDrag: CGFloat?

    private var tabs: [MainTab] { MainTab.allCases }
    private var tabIndex: Int { tabs.firstIndex(of: tab) ?? 0 }
    private var slide: Animation { .spring(response: 0.38, dampingFraction: 0.9) }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            ZStack(alignment: .bottom) {
                Theme.groupedBackground.ignoresSafeArea()

                HStack(spacing: 0) {
                    ForEach(tabs, id: \.id) { item in
                        page(item)
                            .frame(width: width)
                            .allowsHitTesting(item == tab && pageDrag == nil)
                    }
                }
                .offset(x: -CGFloat(tabIndex) * width + (pageDrag ?? 0))
                .animation(nil, value: appearance.resolvedScheme)
                .simultaneousGesture(pageSwipe(width: width))

                if !detailActive {
                    LiquidTabBar(tab: tab, onSelect: selectTab)
                }
            }
        }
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

    /// 车辆页顶部是深色主视觉铺到状态栏，图标文字要白色才看得清；
    /// 其余页是浅色底，用系统默认（浅色模式黑字 / 深色模式白字）。
    private func applyStatusBar() {
        UIApplication.shared.statusBarStyle = (tab == .vehicle) ? .lightContent : .default
    }

    private func selectTab(_ item: MainTab) {
        guard item != tab else { return }
        withAnimation(slide) { tab = item }
    }

    /// 横向跟手翻页。松手后页面滑到相邻项，底栏玻璃跟着落下。
    private func pageSwipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .local)
            .onChanged { value in
                guard !detailActive else { return }
                let travel = value.translation.width
                if pageDrag == nil {
                    guard abs(travel) > abs(value.translation.height) * 1.4 else { return }
                }
                var offset = travel
                if (tabIndex == 0 && offset > 0) || (tabIndex == tabs.count - 1 && offset < 0) {
                    offset *= 0.35
                }
                pageDrag = offset
            }
            .onEnded { value in
                guard pageDrag != nil else { return }
                let travel = value.translation.width
                let predicted = value.predictedEndTranslation.width
                let commit = abs(travel) > width * 0.22 || abs(predicted) > width * 0.35
                var target = tab
                if commit, (travel < 0 || predicted < 0), tabIndex < tabs.count - 1 {
                    target = tabs[tabIndex + 1]
                } else if commit, (travel > 0 || predicted > 0), tabIndex > 0 {
                    target = tabs[tabIndex - 1]
                }
                withAnimation(slide) {
                    pageDrag = nil
                    tab = target
                }
            }
    }

    @ViewBuilder
    private func page(_ item: MainTab) -> some View {
        pageContent(item)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.groupedBackground)
    }

    @ViewBuilder
    private func pageContent(_ item: MainTab) -> some View {
        switch item {
        case .vehicle: VehicleView()
        case .device: DeviceTabView()
        case .mirror: MirrorView()
        case .settings:
            // 「我的」切走才卸掉（卸载时机见 onChange(of: tab)），其余三页常驻
            if settingsMounted {
                SettingsView()
            } else {
                Color.clear
            }
        }
    }
}

/// 设备详情推入时由 DeviceTabView 上抛 true：主界面隐藏 Tab 栏
struct DeviceDetailActiveKey: PreferenceKey {
    static var defaultValue: Bool = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// 底部 Tab：iOS 26 用系统 Liquid Glass，更早系统用同一布局的薄材质。
/// 选中玻璃和页面一起滑到下一项后落下。
private struct LiquidTabBar: View {
    let tab: MainTab
    let onSelect: (MainTab) -> Void
    @Namespace private var tabGlass

    /// 滑过去再停住，不回弹。
    private var slide: Animation {
        .spring(response: 0.38, dampingFraction: 0.9)
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            nativeBody
        } else {
            legacyBody
        }
        #else
        legacyBody
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var nativeBody: some View {
        GlassEffectContainer(spacing: 0) {
            tabRow
                .padding(4)
                .glassEffect(.regular, in: Capsule())
        }
        .frame(maxWidth: 420)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .animation(slide, value: tab)
    }
    #endif

    private var legacyBody: some View {
        tabRow
            .padding(4)
            .background(Capsule(style: .continuous).fill(.ultraThinMaterial))
            .frame(maxWidth: 420)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .animation(slide, value: tab)
    }

    private var tabRow: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases) { item in
                itemButton(item)
            }
        }
    }

    private func itemButton(_ item: MainTab) -> some View {
        let selected = tab == item
        return Button {
            onSelect(item)
        } label: {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                nativeLabel(item, selected: selected)
            } else {
                legacyLabel(item, selected: selected)
            }
            #else
            legacyLabel(item, selected: selected)
            #endif
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityLabel(item.title)
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    @ViewBuilder
    private func nativeLabel(_ item: MainTab, selected: Bool) -> some View {
        let label = tabLabel(item, selected: selected)
        if selected {
            label
                .glassEffect(.regular.interactive(), in: Capsule())
                .glassEffectID("main-tab", in: tabGlass)
        } else {
            label
        }
    }
    #endif

    private func legacyLabel(_ item: MainTab, selected: Bool) -> some View {
        tabLabel(item, selected: selected)
            .background {
                if selected {
                    Capsule(style: .continuous)
                        .fill(.regularMaterial)
                        .matchedGeometryEffect(id: "main-tab", in: tabGlass)
                }
            }
    }

    private func tabLabel(_ item: MainTab, selected: Bool) -> some View {
        VStack(spacing: 2) {
            Image(systemName: selected ? item.activeIcon : item.icon)
                .font(.system(size: 17, weight: .semibold))
                .symbolRenderingMode(.monochrome)
            Text(item.title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(selected ? Color.primary : Color.secondary)
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .contentShape(Rectangle())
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

