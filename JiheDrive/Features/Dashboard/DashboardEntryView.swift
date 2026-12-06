import SwiftUI

/// Stage 2 routing host. No fake theme frames or enabled dashboard casting
/// before the authorized native renderer and projection coordinator are integrated.
@MainActor
struct DashboardEntryView: View {
    private enum Section: String, CaseIterable {
        case dashboard = "仪表"
        case themes = "主题"
    }

    @State private var section: Section = .dashboard
    @State private var showingCarPlay = false
    #if canImport(NinebotDashCore) && AXILANE_NATIVE_TRANSPORT && DEBUG
    @StateObject private var bench = NativeBenchProjectionController()
    @Environment(\.activeMainTab) private var activeTab
    @Environment(\.scenePhase) private var scenePhase
    #endif
    #if canImport(NinebotDashCore)
    @StateObject private var themeStore = NativeThemeStore()
    @State private var showingSettings = false
    #endif

    var body: some View {
        ZStack(alignment: .top) {
            dashboardPage
                .opacity(showingCarPlay ? 0 : 1)
                .allowsHitTesting(!showingCarPlay)
                .accessibilityHidden(showingCarPlay)

            // Never conditionally destroy the original controller merely because
            // the user switches to the dashboard or theme segment.
            VStack(spacing: 0) {
                HStack {
                    Button {
                        showingCarPlay = false
                    } label: {
                        Label("仪表", systemImage: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(.horizontal, BentoTokens.pageInset)
                MirrorView()
            }
            .background(BentoTokens.canvas)
            .opacity(showingCarPlay ? 1 : 0)
            .allowsHitTesting(showingCarPlay)
            .accessibilityHidden(!showingCarPlay)
        }
        .background(BentoTokens.canvas)
        #if canImport(NinebotDashCore)
        .sheet(isPresented: $showingSettings) { NativeDashboardSettings(store: themeStore) }
        #endif
        #if canImport(NinebotDashCore) && AXILANE_NATIVE_TRANSPORT && DEBUG
        .onChange(of: activeTab) { _, value in if value != .mirror { bench.stop(reason: "离开仪表 Tab") } }
        .onChange(of: scenePhase) { _, value in if value != .active { bench.stop(reason: "离开前台") } }
        .onChange(of: section) { _, value in if value != .dashboard { bench.stop(reason: "切换主题页") } }
        .onChange(of: showingCarPlay) { _, value in if value { bench.stop(reason: "进入 CarPlay") } }
        .onChange(of: showingSettings) { _, value in if value { bench.stop(reason: "打开设置") } }
        .onDisappear { bench.stop(reason: "仪表页面离开") }
        #endif
    }

    private var dashboardPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BentoTokens.spacing) {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                    ForEach(Section.allCases, id: \.self) { item in
                        Button {
                            section = item
                        } label: {
                            Text(item.rawValue)
                                .font(.headline)
                                .foregroundStyle(section == item ? BentoTokens.coloredInk : Color.white)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                                .background(section == item ? BentoTokens.accentFill : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(section == item ? .isSelected : [])
                    }
                }
                .padding(4)
                .background(Color(hex: BentoTokens.ink), in: Capsule())
                #if canImport(NinebotDashCore)
                    Button { showingSettings = true } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(BentoTokens.text)
                            .frame(width: 48, height: 48)
                            .background(BentoTokens.surface, in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel("设置")
                #endif
                }

                if section == .dashboard {
                    #if canImport(NinebotDashCore)
                    if !showingCarPlay, !showingSettings, let theme = themeStore.activeTheme {
                        VStack(alignment: .leading, spacing: 8) {
                            #if AXILANE_NATIVE_TRANSPORT && DEBUG
                            if bench.phase == .idle {
                                NativeDashboardPreview(model: themeStore.model, theme: theme, guides: themeStore.guides, allowsLive: true, maxScaleKmh: themeStore.maxScaleKmh)
                            } else {
                                Text("台架模拟投屏中 · 手机预览暂停").font(.footnote)
                            }
                            #else
                            NativeDashboardPreview(model: themeStore.model, theme: theme, guides: themeStore.guides, allowsLive: true, maxScaleKmh: themeStore.maxScaleKmh)
                            #endif
                            Button("切换主题") { section = .themes }
                                .font(.footnote)
                        }
                        .padding(BentoTokens.cardInset)
                        .background(BentoTokens.surface, in: RoundedRectangle(cornerRadius: BentoTokens.cardRadius))
                    }
                    #else
                    pendingCard("仪表引擎尚未接入", detail: "当前开发版本仅提供原有 CarPlay；原生仪表、自动分辨率和投屏设置待集成。")
                    #endif
                    #if canImport(NinebotDashCore) && AXILANE_NATIVE_TRANSPORT && DEBUG
                    NativeBenchProjectionCard(controller: bench, store: themeStore)
                    #endif
                    DashboardBatteryStatusCard()
                    Text("车辆与导航")
                        .font(.headline)
                        .foregroundStyle(BentoTokens.text)
                    BentoActionRow(title: "CarPlay", subtitle: "本机 CarPlay · 原有投屏功能", symbol: "airplayvideo", accent: .lavender) {
                        showingCarPlay = true
                    }
                } else {
                    #if canImport(NinebotDashCore)
                    if !showingCarPlay && !showingSettings { NativeThemeGallery(store: themeStore) }
                    #else
                    pendingCard("主题引擎尚未接入", detail: "默认构建尚未启用原生引擎；独立开发预览需使用固定版本的 NinebotDashCore。")
                    #endif
                }
            }
            .padding(BentoTokens.pageInset)
            .padding(.bottom, 118)
        }
    }

    private func pendingCard(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(detail).font(.footnote)
        }
        .foregroundStyle(BentoTokens.coloredInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(BentoTokens.cardInset)
        .background(BentoAccent.lavender.fill, in: RoundedRectangle(cornerRadius: BentoTokens.cardRadius))
    }
}
