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
    /// 设备详情页已推入：隐藏悬浮 Tab 栏，把横滑还给系统返回手势
    @State private var detailActive = false
    /// 「我的」页挂载开关：车辆/设备/CarPlay 三页常驻（3D·主题视频·BLE·投屏不卸不重载），
    /// 「我的」切走后延迟卸载、切回时重新挂载（积分/资料每次进入都是新的）
    @State private var settingsMounted = false
    @State private var settingsUnloadTask: Task<Void, Never>?
    /// 切 Tab 时短暂冻结背景视频与 3D WebGL，避免和液态胶囊抢合成。
    @State private var pageTransitioning = false
    @State private var pageTransitionHold: Task<Void, Never>?
    @State private var pageTransitionArmAt: TimeInterval = 0

    private var tabs: [MainTab] { MainTab.allCases }

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)

            ZStack(alignment: .bottom) {
                Theme.groupedBackground.ignoresSafeArea()

                // 叠放、不横滑。车辆/设备/CarPlay 常驻，只切可见性。
                ZStack {
                    ForEach(tabs, id: \.id) { item in
                        page(item, width: w)
                    }
                }
                .frame(width: w, height: geo.size.height, alignment: .top)
                .animation(nil, value: appearance.resolvedScheme)

                if !detailActive {
                    LiquidTabBar(tab: tab, onSelect: selectTab)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .environment(\.activeMainTab, tab)
        .environment(\.pageTransitioning, pageTransitioning)
        .onPreferenceChange(DeviceDetailActiveKey.self) { active in
            withAnimation(Motion.page) { detailActive = active }
        }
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

    /// 切 Tab 时短冻视频/3D，避免和液态胶囊抢合成。
    private func holdPageTransitionFreeze(nanoseconds: UInt64 = 300_000_000) {
        pageTransitioning = true
        let now = ProcessInfo.processInfo.systemUptime
        guard now - pageTransitionArmAt >= 0.25 else { return }
        pageTransitionArmAt = now
        pageTransitionHold?.cancel()
        pageTransitionHold = Task {
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            pageTransitioning = false
        }
    }

    /// 底栏胶囊用弹簧；页面硬切（用户要求：无过渡动画）。
    private func selectTab(_ item: MainTab) {
        guard item != tab else { return }
        tab = item
    }

    @ViewBuilder
    private func page(_ item: MainTab, width: CGFloat) -> some View {
        let current = item == tab
        pageContent(item)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .frame(width: width)
            .background(Theme.groupedBackground)
            .opacity(current ? 1 : 0)
            .allowsHitTesting(current)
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

/// 悬浮 Tab：对齐 iOS 26 Liquid Glass TabView（掘金 / WWDC25）。
/// 选中项 = 图标+标题的独立玻璃片（跟内容尺寸走），未选中只留图标均分剩余空间。
/// 部署 iOS 17：glassEffect 用材质+matchedGeometry 模拟；iOS 26+ 走系统液态玻璃。
private struct LiquidTabBar: View {
    let tab: MainTab
    let onSelect: (MainTab) -> Void
    @Namespace private var tabGlass
    @State private var barWidth: CGFloat = 1
    @State private var dragX: CGFloat?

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
                .padding(5)
                .glassEffect(.regular, in: Capsule())
        }
        .frame(maxWidth: 360)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .animation(Motion.liquidTab, value: tab)
    }
    #endif

    private var legacyBody: some View {
        tabRow
            .padding(5)
            .background {
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)
                    // 顶部镜面内高光（Liquid Glass：上亮下暗的玻璃厚度感）
                    .overlay {
                        LinearGradient(colors: [.white.opacity(0.30), .clear],
                                       startPoint: .top, endPoint: .center)
                            .clipShape(Capsule(style: .continuous))
                            .allowsHitTesting(false)
                    }
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                    }
            }
            .shadow(color: Color.black.opacity(0.16), radius: 20, x: 0, y: 8)
            .shadow(color: Color.black.opacity(0.06), radius: 3, x: 0, y: 1)
            .frame(maxWidth: 360)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .animation(Motion.liquidTab, value: tab)
    }

    private var tabRow: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases) { item in
                itemButton(item)
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { barWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, width in barWidth = width }
            }
        }
        .contentShape(Capsule())
        .simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .local)
                .onChanged { value in
                    dragX = value.location.x
                }
                .onEnded { value in
                    onSelect(tab(at: value.location.x, width: barWidth))
                    withAnimation(Motion.liquidTab) { dragX = nil }
                }
        )
    }

    private func tab(at x: CGFloat, width: CGFloat) -> MainTab {
        let all = MainTab.allCases
        let n = all.count
        let i = min(max(Int((x / max(width, 1)) * CGFloat(n)), 0), n - 1)
        return all[i]
    }

    /// 滑动悬停命中的 tab：拖动经过哪个亮哪个，松手才切页
    private var hoverItem: MainTab? {
        guard let x = dragX else { return nil }
        return tab(at: x, width: barWidth)
    }

    private func itemButton(_ item: MainTab) -> some View {
        let selected = tab == item
        let hovered = dragX != nil && hoverItem == item && !selected
        return Button {
            onSelect(item)
        } label: {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                nativeItemLabel(item, selected: selected)
                    .scaleEffect(hovered ? 1.02 : 1)
                    .background {
                        if hovered {
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.40))
                        }
                    }
                    .animation(.easeOut(duration: 0.25), value: hovered)
            } else {
                legacyItemLabel(item, selected: selected)
                    .scaleEffect(hovered ? 1.02 : 1)
                    .background {
                        if hovered {
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.40))
                        }
                    }
                    .animation(.easeOut(duration: 0.25), value: hovered)
            }
            #else
            legacyItemLabel(item, selected: selected)
                .scaleEffect(hovered ? 1.02 : 1)
                .background {
                    if hovered {
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.40))
                    }
                }
                .animation(.easeOut(duration: 0.25), value: hovered)
            #endif
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityLabel(item.title)
    }

    #if compiler(>=6.2)
    /// 玻璃挂在选中标签本体上（图标在玻璃之上），glassEffectID 跨 Tab 液态形变。
    @available(iOS 26.0, *)
    @ViewBuilder
    private func nativeItemLabel(_ item: MainTab, selected: Bool) -> some View {
        let label = tabLabel(item, selected: selected)
        if selected {
            label
                .glassEffect(.regular.interactive(), in: Capsule())
                .glassEffectID("main-tab-selection", in: tabGlass)
        } else {
            label
        }
    }
    #endif

    private func legacyItemLabel(_ item: MainTab, selected: Bool) -> some View {
        tabLabel(item, selected: selected)
            .background {
                if selected {
                    // 选中片：白 0.6 级亮度 + 顶部镜面渐变 + 微高光点（CSDN Liquid Glass 规范）
                    Capsule(style: .continuous)
                        .fill(.regularMaterial)
                        .overlay {
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.55))
                        }
                        .overlay(alignment: .top) {
                            LinearGradient(colors: [.white.opacity(0.55), .clear],
                                           startPoint: .top, endPoint: .center)
                                .clipShape(Capsule(style: .continuous))
                                .allowsHitTesting(false)
                        }
                        .overlay(alignment: .topLeading) {
                            Circle()
                                .fill(Color.white.opacity(0.65))
                                .frame(width: 16, height: 16)
                                .blur(radius: 5)
                                .offset(x: 12, y: 2)
                                .allowsHitTesting(false)
                        }
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.75), lineWidth: 0.8)
                        }
                        .shadow(color: Color.black.opacity(0.10), radius: 8, y: 2)
                        .matchedGeometryEffect(id: "main-tab-selection", in: tabGlass)
                }
            }
    }

    /// 选中：图标+标题，宽度跟内容；未选中：仅图标，均分剩下的栏宽。
    private func tabLabel(_ item: MainTab, selected: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: selected ? item.activeIcon : item.icon)
                .font(.system(size: 17, weight: .semibold))
                .symbolRenderingMode(.monochrome)
            if selected {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .foregroundStyle(selected ? Color.primary : Color.secondary)
        .padding(.horizontal, selected ? 16 : 0)
        .frame(height: 44)
        .frame(maxWidth: selected ? nil : .infinity)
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

    /// 主界面翻页拖动/落定动画进行中：车辆页据此把背景视频与 3D WebGL 静帧，
    /// 拖动窗口内不参与逐帧合成（VehicleView 折进 screenActive）。
    var pageTransitioning: Bool {
        get { self[PageTransitioningKey.self] }
        set { self[PageTransitioningKey.self] = newValue }
    }
}

private struct PageTransitioningKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension Motion {
    /// 详情页收起 Tab 栏等短位移。
    static let page: Animation = .interactiveSpring(response: 0.35, dampingFraction: 0.88, blendDuration: 0.1)
    /// 底栏液态胶囊：跟手不黏，玻璃片快速落位（用户反馈 0.52 弹簧拖残影）
    static let liquidTab: Animation = .spring(response: 0.3, dampingFraction: 0.85, blendDuration: 0.1)
}

