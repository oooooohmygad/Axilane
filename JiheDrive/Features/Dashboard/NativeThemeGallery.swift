#if canImport(NinebotDashCore)
import SwiftUI
import NinebotDashCore

/// Original registry metadata and favorites format, with Bento phone chrome.
/// Unreviewed themes remain discoverable as metadata, not rendered or applied.
@MainActor
struct NativeThemeGallery: View {
    @ObservedObject var store: NativeThemeStore
    @State private var category: NativeThemeSelection.Category = .all
    @State private var style: ThemeStyleTag?
    @State private var inspected: DashboardTheme?
    @State private var fullScreen = false

    private var visible: [DashboardTheme] {
        NativeThemeSelection.filtered(category: category, style: style, favorites: store.favorites)
    }
    private var focused: DashboardTheme? {
        if let inspected, visible.contains(inspected) { return inspected }
        if let active = store.activeTheme, visible.contains(active) { return active }
        return visible.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let theme = focused {
                VStack(alignment: .leading, spacing: 10) {
                    if NativeThemeSelection.canRender(theme, model: store.model) {
                        if !fullScreen {
                            NativeDashboardPreview(model: store.model, theme: theme, guides: store.guides, maxScaleKmh: store.maxScaleKmh)
                        }
                    } else {
                        Text(theme.displayName)
                            .font(.headline)
                        Text(theme.author + " · " + theme.tier.displayName)
                            .font(.footnote)
                        Text(theme.compatibility.supports(model: store.model)
                             ? "原生资源及功能待核查，暂不启用"
                             : "与当前仪表型号不兼容")
                            .font(.footnote).foregroundStyle(BentoTokens.secondary)
                    }
                    HStack {
                        Button { step(-1) } label: { Image(systemName: "chevron.left") }
                            .disabled(visible.count < 2).accessibilityLabel("上一个主题")
                        Spacer()
                        Button { fullScreen = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                            .disabled(!NativeThemeSelection.canRender(theme, model: store.model))
                            .accessibilityLabel("全屏预览")
                        Button { store.toggleFavorite(theme) } label: {
                            Image(systemName: store.favorites.contains(theme) ? "star.fill" : "star")
                        }.accessibilityLabel(store.favorites.contains(theme) ? "取消收藏" : "收藏")
                        Spacer()
                        Button { step(1) } label: { Image(systemName: "chevron.right") }
                            .disabled(visible.count < 2).accessibilityLabel("下一个主题")
                    }.buttonStyle(.bordered)
                    Button { store.apply(theme) } label: {
                        Text(store.activeTheme == theme ? "使用中" : "应用主题")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(BentoTokens.accentFill)
                    .foregroundStyle(BentoTokens.coloredInk)
                    .disabled(store.activeTheme == theme ||
                              !NativeThemeSelection.canRender(theme, model: store.model))
                }
                .padding(BentoTokens.cardInset)
                .background(BentoTokens.surface, in: RoundedRectangle(cornerRadius: BentoTokens.cardRadius))
            }
            Picker("仪表尺寸", selection: Binding(get: { store.model }, set: store.selectModel)) {
                ForEach(NinebotDashboardModel.allCases) { model in
                    Text(model.displayName + " · " + model.resolutionText).tag(model)
                }
            }
            Toggle("显示仪表避让区", isOn: $store.guides)
            Picker("来源", selection: $category) {
                ForEach(NativeThemeSelection.Category.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }.pickerStyle(.segmented)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    filterButton("全部风格", value: nil)
                    ForEach(ThemeStyleTag.allCases) { tag in
                        filterButton(tag.displayName, value: tag)
                    }
                }
            }
            Text("\(visible.count) 款 · 上游主题目录")
                .font(.caption).foregroundStyle(BentoTokens.secondary)
            if visible.isEmpty {
                Text("当前筛选暂无主题").font(.footnote)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(visible) { theme in
                    Button {
                        inspected = theme
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            if !fullScreen { NativeThemeThumbnail(theme: theme, model: store.model, scale: store.maxScaleKmh) }
                            Text(theme.displayName).font(.subheadline.weight(.semibold))
                            Text(theme.author).font(.caption)
                            Text(theme.tier.shortBadge + " · " +
                                 (store.activeTheme == theme ? "使用中" :
                                  NativeThemeSelection.canRender(theme, model: store.model) ? "可预览" : "待核查"))
                                .font(.caption2)
                        }
                        .foregroundStyle(BentoTokens.text)
                        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                        .padding(10)
                        .background(BentoTokens.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(focused == theme ? BentoAccent.lavender.fill : .clear, lineWidth: 2))
                    }.buttonStyle(.plain)
                    .accessibilityAddTraits(focused == theme ? .isSelected : [])
                }
            }
        }
        .fullScreenCover(isPresented: $fullScreen) {
            VStack(spacing: 16) {
                HStack {
                    Text("全屏主题预览").font(.headline)
                    Spacer()
                    Button("完成") { fullScreen = false }
                }
                Spacer()
                if let theme = focused, NativeThemeSelection.canRender(theme, model: store.model) {
                    NativeDashboardPreview(model: store.model, theme: theme, guides: store.guides,
                                           maxScaleKmh: store.maxScaleKmh)
                }
                Spacer()
            }
            .padding(16)
            .background(BentoTokens.canvas.ignoresSafeArea())
        }
        .onAppear { inspected = store.activeTheme }
        .onChange(of: category) { _, _ in reconcile() }
        .onChange(of: style) { _, _ in reconcile() }
        .onChange(of: store.favorites) { _, _ in reconcile() }
    }

    private func filterButton(_ label: String, value: ThemeStyleTag?) -> some View {
        Button { style = value } label: {
            Text(label).font(.footnote)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(style == value ? BentoTokens.coloredInk : BentoTokens.text)
                .background(style == value ? BentoAccent.lavender.fill : BentoTokens.surface, in: Capsule())
        }.buttonStyle(.plain)
    }

    private func reconcile() {
        guard !visible.isEmpty else { inspected = nil; return }
        if let focused, visible.contains(focused) { return }
        inspected = visible.first
    }

    private func step(_ direction: Int) {
        guard !visible.isEmpty else { return }
        let index = focused.flatMap { visible.firstIndex(of: $0) } ?? 0
        inspected = visible[(index + direction + visible.count) % visible.count]
    }
}
#endif
