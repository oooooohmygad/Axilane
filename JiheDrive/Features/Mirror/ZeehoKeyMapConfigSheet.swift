import SwiftUI

/// 仪表 PXC 把手按键键位配置（ZeehoKeyMapConfig 编辑器）。
/// 按实体车把布局还原：左上表盘键（仪表原生切屏，不回注）+ 右上 * 键 +
/// 中央十字（▲上移 / BACK 返回 / SET 确认 / ▼下移）。每键点按选动作，即时保存热更新。
struct ZeehoKeyMapConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var config: ZeehoKeyMapConfig = ZeehoKeyMapConfig.load()
    let onChanged: (ZeehoKeyMapConfig) -> Void

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    physicalLayout
                    AppleCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("生效条件", systemImage: "info.circle")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.label)
                            Text("「仪表投屏」开启后，把手按键由仪表经 PXC 帧上报（0x10350/0x20），按上面的映射回注 CarPlay；投屏未开时不生效。修改即时保存并热更新，无需重连。")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, Theme.page)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .background(Theme.groupedBackground)
            .navigationTitle("车把按键")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    // MARK: 物理布局还原

    private var physicalLayout: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                // 左上：表盘键（仪表原生切屏，不回注 CarPlay）
                VStack(spacing: 4) {
                    keyChip(label: "表盘", sub: "原生切屏", tint: Color(white: 0.55), icon: "gauge",
                            action: nil, menu: nil)
                    Text("仪表原生切屏")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.tertiary)
                }
                Spacer(minLength: 0)
                // 右上：* 键（短按/双击/长按三路，入口菜单）
                VStack(spacing: 4) {
                    let starAction: ZeehoKeyAction = config.customShort == .none ? config.customLong : config.customShort
                    keyChip(label: "✱", sub: "* 键", tint: Theme.brand, icon: "star.fill",
                            action: starAction, menu: starMenu)
                    Text("短按 · 双击 · 长按")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.tertiary)
                }
            }

            VStack(spacing: 10) {
                keyChip(label: "▲", sub: "上移", tint: Theme.brand, icon: "arrow.up",
                        action: config.upAction, menu: simpleMenu($config.upAction))
                HStack(spacing: 10) {
                    keyChip(label: "BACK", sub: "返回", tint: Theme.brand, icon: "arrow.uturn.backward",
                            action: config.backAction, menu: simpleMenu($config.backAction))
                    Capsule()
                        .fill(LinearGradient(colors: [Color(white: 0.35), Color(white: 0.55), Color(white: 0.35)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 18, height: 46)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 0.8))
                    keyChip(label: "SET", sub: "确认", tint: Theme.brand, icon: "checkmark",
                            action: config.setAction, menu: simpleMenu($config.setAction))
                }
                keyChip(label: "▼", sub: "下移", tint: Theme.brand, icon: "arrow.down",
                        action: config.downAction, menu: simpleMenu($config.downAction))
            }

            Text("点任意按键块选动作；改动即时保存并热更新投屏中的按键映射")
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.07, green: 0.08, blue: 0.11))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        )
        .environment(\.colorScheme, .dark)
    }

    // MARK: 按键块

    private func keyChip(label: String, sub: String, tint: Color, icon: String,
                         action: ZeehoKeyAction?,
                         menu: (() -> AnyView)? = nil) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
            Text(label)
                .font(.system(size: label.count > 2 ? 11 : 14, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            Text(sub)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            if let action {
                Text(action.shortLabel)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
            }
        }
        .frame(width: 92, height: 78)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(white: 0.14))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
        )
        .modifier(ChipMenuWrapper(menuItems: menu))
    }

    /// * 键三路菜单项：短按 / 双击 / 长按 各自独立选动作
    private var starMenu: (() -> AnyView) {
        {
            AnyView(
                Group {
                    Menu("* 键 短按") { actionPicker(binding: $config.customShort) }
                    Menu("* 键 双击") { actionPicker(binding: $config.customDouble) }
                    Menu("* 键 长按") { actionPicker(binding: $config.customLong) }
                }
            )
        }
    }

    private func simpleMenu(_ binding: Binding<ZeehoKeyAction>) -> (() -> AnyView) {
        { AnyView(actionPicker(binding: binding)) }
    }

    @ViewBuilder
    private func actionPicker(binding: Binding<ZeehoKeyAction>) -> some View {
        ForEach(ZeehoKeyAction.allCases, id: \.self) { action in
            Button {
                binding.wrappedValue = action
                save()
            } label: {
                if binding.wrappedValue == action {
                    Label(action.title, systemImage: "checkmark")
                } else {
                    Text(action.title)
                }
            }
        }
    }

    private func save() {
        config.save()
        onChanged(config)
    }
}

/// 把 Menu 透明覆盖整个按键块：块本身即菜单触发区（label 用 Color.clear 撑满），
/// 菜单项由调用方以闭包提供（* 键为三路子菜单）。
private struct ChipMenuWrapper: ViewModifier {
    let menuItems: (() -> AnyView)?

    func body(content: Content) -> some View {
        if let menuItems {
            content.overlay(
                Menu {
                    menuItems()
                } label: {
                    Color.clear
                        .contentShape(Rectangle())
                }
            )
        } else {
            content
        }
    }
}
