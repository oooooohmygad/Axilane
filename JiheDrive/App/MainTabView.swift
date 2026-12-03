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
    /// 手指拖动时的临时位移（左滑为负），松手后归零
    @State private var dragOffset: CGFloat = 0
    /// 手势方向锁：起点判定一次，之后整个手势只认这个方向
    @State private var panAxis: Axis? = nil
    /// 手指还在屏幕上：拖动位移绝不跟动画，避免「贴着乱抖」
    @State private var isDragging = false
    /// 设备详情页已推入：隐藏悬浮 Tab 栏、禁用横滑翻页，把横滑还给系统返回手势
    @State private var detailActive = false
    /// 「我的」页挂载开关：车辆/设备/CarPlay 三页常驻（3D·主题视频·BLE·投屏不卸不重载），
    /// 「我的」切走后延迟卸载、切回时重新挂载（积分/资料每次进入都是新的）
    @State private var settingsMounted = false
    /// 翻页动画结束后再卸「我的」，避免滑出动画中途闪空
    @State private var settingsUnloadTask: Task<Void, Never>?
    /// 翻页拖动/动画窗口冻结重层：背景视频与 3D WebGL 在窗口内静帧（松手落定后恢复）。
    /// 高帧（120fps）后每帧预算减半，拖动窗口内最贵的合成参与者就是这两层。
    @State private var pageTransitioning = false
    @State private var pageTransitionHold: Task<Void, Never>?
    @State private var pageTransitionArmAt: TimeInterval = 0

    private var tabs: [MainTab] { MainTab.allCases }
    private var index: Int { tabs.firstIndex(of: tab) ?? 0 }

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)

            ZStack(alignment: .bottom) {
                Theme.groupedBackground.ignoresSafeArea()

                // 四个页面并排摆放，整条 HStack 跟着索引位移，拖动时再叠加手指位移
                HStack(alignment: .top, spacing: 0) {
                    ForEach(tabs.indices, id: \.self) { i in
                        page(tabs[i], width: w, pageIndex: i)
                    }
                }
                .frame(width: w * CGFloat(tabs.count), height: geo.size.height, alignment: .topLeading)
                .offset(x: -CGFloat(index) * w + dragOffset)
                // 拖动中关掉隐式动画，否则 spring 会和手指抢位移，看起来像贴着乱抖
                .animation(isDragging ? nil : Motion.page, value: tab)
                .animation(isDragging ? nil : Motion.page, value: dragOffset)
                .animation(nil, value: appearance.resolvedScheme)
                .frame(width: w, height: geo.size.height, alignment: .topLeading)
                .clipShape(HorizontalClip())
                .contentShape(Rectangle())
                // 全页横滑翻页：唯一的手势来源。
                // 早先这里还并行挂了一层「左右 28pt 边缘热区」做兜底，
                // 结果是同一根手指同时驱动两个 pageDrag——热区面板还压进了
                // 预览卡片的边缘（卡片离屏只有 8pt），既会把车机触控误判成翻页，
                // 又会在两个手势各自结束时连翻两页。热区已删除：
                // 边缘起手由下面 canStart 的第一个条件覆盖，不需要第二份手势。
                //
                // CarPlay 页（mirror）整页就是一块可操作画面，横滑属于车机触控，
                // 不参与翻页（`including: .none` 连识别器都不挂，避免和预览的
                // pan 抢仲裁）；该页切页走底部悬浮 Tab。
                .simultaneousGesture(
                    pageDrag(width: w, canStart: { start in
                        if start.x < 28 || start.x > w - 28 { return true }
                        if tab == .vehicle {
                            return start.y > geo.size.height * 0.56
                        }
                        return true
                    }),
                    including: (tab == .mirror || detailActive) ? .none : .all
                )

                // 详情页推入时 Tab 栏收起，详情页获得完整的二级页面视口
                if !detailActive {
                    LiquidTabBar(tab: $tab)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .environment(\.activeMainTab, tab)
        .environment(\.pageTransitioning, pageTransitioning)
        .onPreferenceChange(DeviceDetailActiveKey.self) { active in
            // 手势被临时摘掉（进详情 / 切到 CarPlay 页）时 onEnded 不会来，
            // 状态必须在这里收尾，否则 isDragging 卡住会让后续翻页永远没有动画、
            // dragOffset 卡住会让页面整体错位
            if active {
                panAxis = nil
                isDragging = false
                dragOffset = 0
            }
            withAnimation(Motion.page) { detailActive = active }
        }
        .sensoryFeedback(.selection, trigger: tab)
        .onAppear(perform: applyStatusBar)
        .onChange(of: tab) { _, newTab in
            // 点底栏切页时清掉残留位移，避免和翻页动画叠在一起抖一下
            if !isDragging { dragOffset = 0 }
            // 底栏点按/拖动落定都带 0.35s 翻页 spring：窗口内冻结重层
            holdPageTransitionFreeze()
            applyStatusBar()
            // 「我的」挂载管理：进入即挂载；切走等翻页动画（0.35s spring）结束后再卸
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

    /// 冻结租约：拖动事件至多每 0.25s 续一次（手指按多久都不断租），
    /// 最后一次续租后 0.55s 解冻——覆盖 Motion.page（0.35/0.88 spring）落定全程。
    private func holdPageTransitionFreeze() {
        pageTransitioning = true
        let now = ProcessInfo.processInfo.systemUptime
        guard now - pageTransitionArmAt >= 0.25 else { return }
        pageTransitionArmAt = now
        pageTransitionHold?.cancel()
        pageTransitionHold = Task {
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled else { return }
            pageTransitioning = false
        }
    }

    @ViewBuilder
    private func page(_ item: MainTab, width: CGFloat, pageIndex i: Int) -> some View {
        // travel：该页相对视口的水平偏移，0 表示正中对齐
        let travel: CGFloat = CGFloat(i - index) * width + dragOffset
        let progress: CGFloat = min(1, abs(travel) / width)
        pageContent(item)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .frame(width: width)
            .background(Theme.groupedBackground)
            .clipShape(HorizontalClip())
            .allowsHitTesting(progress < 0.45)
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

    private func pageDrag(width: CGFloat, canStart: @escaping (CGPoint) -> Bool = { _ in true }) -> some Gesture {
        // 起手门槛 18pt：12pt 太浅，手指刚压下带一点横向抖动就进入翻页，
        // 观感像「轻轻一碰就飞页」；18pt 与系统返回手势同一量级。
        DragGesture(minimumDistance: 18, coordinateSpace: .local)
            .onChanged { value in
                // 详情页里横滑属于系统返回手势，主界面不再抢
                guard !detailActive else { return }
                let dx = value.translation.width
                let dy = value.translation.height

                // 方向锁：只判一次。水平要明显强于纵向，否则整段交给页面内 ScrollView。
                if panAxis == nil {
                    guard abs(dx) > 18 || abs(dy) > 18 else { return }
                    // 起手点白名单：车辆页上半是 3D 车模拖拽区，不从中间起手翻页
                    if !canStart(value.startLocation) {
                        panAxis = .vertical
                        return
                    }
                    // 1.8 倍：斜着滑的时候宁可判成纵向（不翻页），
                    // 也不要把「滑一下画面」当成翻页。
                    if abs(dx) > abs(dy) * 1.8 {
                        panAxis = .horizontal
                        isDragging = true
                    } else {
                        panAxis = .vertical
                    }
                }
                // 纵向：不碰 dragOffset，让 ScrollView 自己滚
                guard panAxis == .horizontal else { return }

                // 拖动窗口内冻结视频/3D（租约按 0.25s 续，见 holdPageTransitionFreeze）
                holdPageTransitionFreeze()

                var offset = dx
                // 首尾再往外拖时给阻尼，拖不动但有余量
                if (index == 0 && offset > 0) || (index == tabs.count - 1 && offset < 0) {
                    offset *= 0.28
                }
                // 直接赋值，无 animation，跟手
                dragOffset = offset
            }
            .onEnded { value in
                let horizontal = panAxis == .horizontal
                panAxis = nil
                isDragging = false
                // 松手后的落定动画（回弹或翻页）也走冻结窗口
                if horizontal { holdPageTransitionFreeze() }

                // 纵向手势直接放弃，不做任何翻页动作
                guard horizontal else {
                    if dragOffset != 0 { dragOffset = 0 }
                    return
                }

                let dx = value.translation.width
                let projected = value.predictedEndTranslation.width
                let delta = abs(projected) > abs(dx) ? projected : dx
                // 翻页阈值 0.22 屏宽（≈86pt）：0.2 时半程就判过页，
                // 快速轻扫容易一划就过；抬高后需要更明确的意图。
                let threshold = max(width * 0.22, 72)

                var target = index
                if delta < -threshold {
                    target = min(index + 1, tabs.count - 1)
                } else if delta > threshold {
                    target = max(index - 1, 0)
                }

                // 位移复位和换页放在同一事务里，避免回弹与翻页分成两段
                withAnimation(Motion.page) {
                    dragOffset = 0
                    tab = tabs[target]
                }
            }
    }
}

/// 只裁左右：翻页时不让邻页漏进来，但上下不裁——
/// 页面内容要能顶进状态栏（车辆页的背景视频/壁纸必须铺到屏幕顶），
/// 之前用 `.clipped()` 把 `ignoresSafeArea` 撑出去的部分全裁了，视频就到不了顶。
private struct HorizontalClip: Shape {
    func path(in rect: CGRect) -> Path {
        Path(
            CGRect(
                x: rect.minX,
                y: rect.minY - 3000,
                width: rect.width,
                height: rect.height + 6000
            )
        )
    }
}

/// 设备详情推入时由 DeviceTabView 上抛 true：主界面隐藏 Tab 栏并停用横滑翻页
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
    @Binding var tab: MainTab
    @Namespace private var pill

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
            HStack(spacing: 0) {
                ForEach(MainTab.allCases) { item in
                    itemButton(item)
                }
            }
            .padding(5)
            // 不加 interactive：外层玻璃悬浮在视频/3D 内容上，逐帧触点折射开销大
            // （用户实测切 tab 卡顿的主因）；触控反馈由每个按钮的 PressableStyle 承担
            .glassEffect(.regular, in: Capsule())
            .frame(maxWidth: 340)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }
    #endif

    /// iOS 17–25：纯自绘玻璃（渐变高光 + 边缘描边模拟，无系统 glassEffect 可用）
    private var legacyBody: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases) { item in
                itemButton(item)
            }
        }
        .padding(5)
        .background { glassBase }
        .overlay { rimLight }
        // 双层阴影：一层大而软的漂浮感 + 一层贴地的接触阴影
        .shadow(color: Theme.softShadow.opacity(0.5), radius: 18, x: 0, y: 8)
        .shadow(color: Theme.softShadow.opacity(0.30), radius: 5, x: 0, y: 2)
        .frame(maxWidth: 340)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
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
            withAnimation(Motion.page) { tab = item }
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
        .buttonStyle(PressableStyle(scale: 0.93, brightness: 0))
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityLabel(item.title)
    }

    /// iOS 26+ 按钮标签：glassEffect 直接挂在「带内容」的视图本体上，
    /// 内容渲染在玻璃之上（挂 background 空形状会被容器合成到内容之上 → 图标文字不可见）。
    /// 未选中 = 玻璃条上的裸图标（主标签色，浅玻璃上深色可读，对齐 Music 样式）；
    /// 选中 = 品牌 tint 玻璃胶囊铺满整格，白字；glassEffectID 跨格子移动时系统做液态形变。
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
        .foregroundStyle(selected ? Color.white : Theme.label)
        .padding(.horizontal, 8)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .modifier(NativePillGlass(active: selected, namespace: pill))
        .contentShape(Rectangle())
    }
    #endif

    /// iOS 17–25 按钮标签：自绘玻璃底 + 常驻胶囊 matchedGeometry 滑动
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
        // 选中态白字：品牌实底胶囊上对比最清晰
        .foregroundStyle(selected ? Color.white : Theme.secondary)
        .padding(.horizontal, 8)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        // 选中胶囊铺满整格：之前只在内容宽度内绘制，未占满的部分看起来像「内边距缝隙」。
        // 四格常驻胶囊（未选中透明 + isSource 切换）：条件 if selected 渲染会导致
        // matchedGeometry 滑动动画时灵时不灵，常驻 + opacity 是稳定做法。
        .background {
            brandPill
                .opacity(selected ? 1 : 0)
                .matchedGeometryEffect(id: "liquid-pill", in: pill, isSource: selected)
        }
        .contentShape(Rectangle())
    }

    /// 选中胶囊：品牌色实底 + 顶部极淡高光。
    /// 上一版「白玻璃片 + 品牌色薄染」被用户否掉：白高光太亮、蓝玻璃片发灰。
    /// 回归实底，只留一层淡光避免死板；滑动动画由四格常驻的 matchedGeometry 保证。
    private var brandPill: some View {
        Capsule(style: .continuous)
            .fill(Theme.brand)
            .overlay(
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.16), .clear],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.55)
                        )
                    )
                    .allowsHitTesting(false)
            )
            .shadow(color: Theme.brand.opacity(0.30), radius: 10, x: 0, y: 4)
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
    /// 翻页：重页面（WebGL/视频层）跟手拖动时合成开销大，动画拖得越长卡顿越明显；
    /// 收紧到 0.35/0.88，切页更干脆，重层被拖动的时间窗口更短。
    static let page: Animation = .interactiveSpring(response: 0.35, dampingFraction: 0.88, blendDuration: 0.1)
}

#if compiler(>=6.2)
/// iOS 26+ 选中胶囊：glassEffect 直接挂在「带内容的标签本体」上（内容在玻璃之上）。
/// 品牌 tint + interactive；glassEffectID 令胶囊跨格子移动时由系统做液态形变。
@available(iOS 26.0, *)
private struct NativePillGlass: ViewModifier {
    let active: Bool
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if active {
            // 不加 interactive：按压反馈由 PressableStyle（缩放）承担，
            // 玻璃层保持静态折射以降低悬浮在视频内容上的逐帧开销
            content
                .glassEffect(.regular.tint(Theme.brand), in: Capsule())
                .glassEffectID("tab-pill", in: namespace)
        } else {
            content
        }
    }
}
#endif
