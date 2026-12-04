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
                    LiquidTabBar(tab: tab, onSelect: selectTab, onScrub: scrubTab)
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
            holdPageTransitionFreeze(nanoseconds: 280_000_000)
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
    private func holdPageTransitionFreeze(nanoseconds: UInt64 = 550_000_000) {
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

    /// 页面立刻换层；液态玻璃胶囊用弹簧形变。
    private func selectTab(_ item: MainTab) {
        guard item != tab else { return }
        withAnimation(Motion.liquidTab) { tab = item }
    }

    /// 手指在底栏上滑过时胶囊跟着走，松手落在当前格。
    private func scrubTab(_ item: MainTab) {
        guard item != tab else { return }
        withAnimation(Motion.liquidTab) { tab = item }
    }

    @ViewBuilder
    private func page(_ item: MainTab, width: CGFloat) -> some View {
        let shown = item == tab
        pageContent(item)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .frame(width: width)
            .background(Theme.groupedBackground)
            .opacity(shown ? 1 : 0)
            .animation(nil, value: tab)
            .allowsHitTesting(shown)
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

/// Liquid Glass 悬浮导航：玻璃胶囊底（镜面高光 + 内缘折射）+ 液态玻璃选中片。
/// 部署目标 iOS 17，系统 glassEffect（iOS 26+）不可用，质感全部自绘：
/// 高光用 plusLighter 白渐变模拟镜面反射，内外两层描边模拟玻璃厚度的边缘折射。
private struct LiquidTabBar: View {
    let tab: MainTab
    let onSelect: (MainTab) -> Void
    var onScrub: ((MainTab) -> Void)? = nil
    @State private var barWidth: CGFloat = 1
    /// 手指在底栏上的 x；非空时玻璃片跟手，松手回落到当前 Tab
    @State private var dragX: CGFloat?

    var body: some View {
        // compiler(>=6.2) ≈ Xcode 26+：glassEffect 等 iOS 26 符号只存在于新 SDK，
        // 老 Xcode（16.4/Swift 6.1）连编译期都找不到符号，#available 挡不住，必须宏剔除。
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
    /// iOS 26+：系统原生 Liquid Glass。
    /// 关键写法：glassEffect 必须挂在「带内容的视图本体」上——内容永远渲染在玻璃之上。
    /// 之前挂在空形状的 background 里，GlassEffectContainer 会把玻璃层合成到
    /// 兄弟内容之上，图标文字全被玻璃盖住（v1.4.1-v1.4.3 图标文字不可见的根因）。
    /// 选中胶囊同样直接挂在按钮内容本体上，glassEffectID 跨按钮移动时系统做液态形变。
    @available(iOS 26.0, *)
    private var nativeBody: some View {
        GlassEffectContainer(spacing: 10) {
            tabRow
                .padding(5)
                .glassEffect(.regular, in: Capsule())
                .frame(maxWidth: 340)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .animation(Motion.liquidTab, value: tab)
    }
    #endif

    private var tabCount: CGFloat { CGFloat(MainTab.allCases.count) }
    private var cellWidth: CGFloat { barWidth / max(tabCount, 1) }
    private var pillWidth: CGFloat { max(cellWidth - 6, 48) }

    private var pillOffset: CGFloat {
        let half = pillWidth / 2
        let minX = 2 as CGFloat
        let maxX = max(minX, barWidth - pillWidth - 2)
        if let dragX {
            return min(max(dragX - half, minX), maxX)
        }
        let index = CGFloat(MainTab.allCases.firstIndex(of: tab) ?? 0)
        return min(max(index * cellWidth + (cellWidth - pillWidth) / 2, minX), maxX)
    }

    private var tabRow: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases) { item in
                itemButton(item)
            }
        }
        .background(alignment: .leading) {
            slidingGlass
                .frame(width: pillWidth, height: 44)
                .offset(x: pillOffset)
                .animation(
                    dragX == nil ? Motion.liquidTab : .interactiveSpring(response: 0.18, dampingFraction: 0.92),
                    value: pillOffset
                )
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
                    (onScrub ?? onSelect)(tab(at: value.location.x, width: barWidth))
                }
                .onEnded { value in
                    (onScrub ?? onSelect)(tab(at: value.location.x, width: barWidth))
                    withAnimation(Motion.liquidTab) { dragX = nil }
                }
        )
    }

    /// 叠在格子上的透明玻璃片：跟手横滑，松手落到当前 Tab。
    private var slidingGlass: some View {
        Capsule(style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay {
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.28), Color.white.opacity(0.06), .clear],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.7)
                        )
                    )
                    .blendMode(.plusLighter)
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.42), lineWidth: 0.8)
            }
            .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 3)
            .allowsHitTesting(false)
    }

    private func tab(at x: CGFloat, width: CGFloat) -> MainTab {
        let all = MainTab.allCases
        let n = all.count
        let i = min(max(Int((x / max(width, 1)) * CGFloat(n)), 0), n - 1)
        return all[i]
    }

    /// iOS 17–25：纯自绘玻璃（渐变高光 + 边缘描边模拟，无系统 glassEffect 可用）

    private var legacyBody: some View {
        tabRow
        .padding(5)
        .background { glassBase }
        .overlay { rimLight }
        // 双层阴影：一层大而软的漂浮感 + 一层贴地的接触阴影
        .shadow(color: Theme.softShadow.opacity(0.5), radius: 18, x: 0, y: 8)
        .shadow(color: Theme.softShadow.opacity(0.30), radius: 5, x: 0, y: 2)
        .frame(maxWidth: 340)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .animation(Motion.liquidTab, value: tab)
    }

    /// 玻璃底：兜底色（材质失效保可见）→ 材质 → 顶部镜面反光带 → 底部内透光
    private var glassBase: some View {
        ZStack {
            Capsule(style: .continuous)
                .fill(Theme.groupedBackground.opacity(0.72))
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
            // 上缘反光带：玻璃顶面镜面反射（强度压低，白高光过亮被用户否过）
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.16), Color.white.opacity(0.04), .clear],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.62)
                    )
                )
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
            // 底面内透光：光在玻璃下缘的漫反射
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.05)],
                        startPoint: UnitPoint(x: 0.5, y: 0.45),
                        endPoint: .bottom
                    )
                )
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
        }
    }

    /// 边缘折射：外圈细亮线（左上强）+ 内收一圈粗描边晕开，模拟光线在玻璃厚度处的聚焦
    private var rimLight: some View {
        ZStack {
            Capsule(style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.35), Color.white.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
            Capsule(style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.18), Color.white.opacity(0.03)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 2.5
                )
                .blur(radius: 1.6)
                .padding(1.2)
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
    }

    private func itemButton(_ item: MainTab) -> some View {
        let selected = tab == item
        return Button {
            onSelect(item)
        } label: {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                nativeItemLabel(item, selected: selected)
            } else {
                legacyItemLabel(item, selected: selected)
            }
            #else
            legacyItemLabel(item, selected: selected)
            #endif
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityLabel(item.title)
    }

    /// iOS 26+：标签在滑动玻璃片之上，选中用品牌色。
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private func nativeItemLabel(_ item: MainTab, selected: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: selected ? item.activeIcon : item.icon)
                .font(.system(size: 15, weight: .semibold))
            if selected {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .foregroundStyle(selected ? Theme.brand : Theme.label)
        .padding(.horizontal, 8)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
    #endif

    /// iOS 17–25：同样叠在滑动玻璃片上。
    private func legacyItemLabel(_ item: MainTab, selected: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: selected ? item.activeIcon : item.icon)
                .font(.system(size: 15, weight: .semibold))
            if selected {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .foregroundStyle(selected ? Theme.brand : Theme.secondary)
        .padding(.horizontal, 8)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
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
    /// 底栏液态胶囊：跨格形变，比点按淡入更黏、更慢回弹。
    static let liquidTab: Animation = .spring(response: 0.52, dampingFraction: 0.78, blendDuration: 0.18)
}

