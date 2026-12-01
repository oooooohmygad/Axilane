import SwiftUI

/// 仪表 PXC 把手按键键位配置（ZeehoKeyMapConfig 编辑器）。
/// 上/下/SET/BACK 各自映射一个动作；`*` 键支持短按/双击/长按三路。
/// 修改即时持久化并回调上层热更新运行中的 translator（无需重连仪表）。
struct ZeehoKeyMapConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var config: ZeehoKeyMapConfig = ZeehoKeyMapConfig.load()
    let onChanged: (ZeehoKeyMapConfig) -> Void

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    keyRow("上键 ▲", icon: "arrow.up.circle", tint: .blue, binding: $config.upAction)
                    keyRow("下键 ▼", icon: "arrow.down.circle", tint: .blue, binding: $config.downAction)
                    keyRow("SET 键", icon: "checkmark.circle", tint: Theme.green, binding: $config.setAction)
                    keyRow("BACK 键", icon: "arrow.uturn.backward.circle", tint: Theme.orange, binding: $config.backAction)
                    keyRow("* 键 短按", icon: "hand.tap", tint: Theme.indigo, binding: $config.customShort)
                    keyRow("* 键 双击", icon: "hand.tap.fill", tint: Theme.indigo, binding: $config.customDouble)
                    keyRow("* 键 长按", icon: "timer", tint: Theme.indigo, binding: $config.customLong)

                    AppleCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("生效条件", systemImage: "info.circle")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.label)
                            Text("「仪表投屏」开启后，把手按键由仪表经 PXC 帧上报（0x10350/0x20），按此映射回注 CarPlay；投屏未开时不生效。修改即时保存并热更新，无需重连。")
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
            .navigationTitle("仪表按键键位")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    // MARK: 键位行

    private func keyRow(_ title: String, icon: String, tint: Color,
                        binding: Binding<ZeehoKeyAction>) -> some View {
        AppleCard(padding: 12) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.label)
                Spacer(minLength: 6)
                Menu {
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
                } label: {
                    HStack(spacing: 5) {
                        Text(binding.wrappedValue.shortLabel)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.brand)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.tertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Theme.brand.opacity(0.10)))
                }
            }
        }
    }

    private func save() {
        config.save()
        onChanged(config)
        MainThreadHangMonitor.note("仪表按键键位更新")
    }
}
