import SwiftUI
import UIKit

/// 3D 车模选择面板。
///
/// 官方接口只给部分车型返回 3D 地址，其余车型（例如 AE4i Pro+）只有静态立绘。
/// 这里让用户直接挑一个官方车模来展示：选择结果同时作用于车辆首页主视觉和骑行回放 3D，
/// 两处共用同一份本地缓存文件。
struct ReplayVehiclePickerSheet: View {
    /// 当前选中的车模 id
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss

    @State private var pendingID: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ReplayVehicleCatalog.models) { model in
                        row(model)
                    }
                } header: {
                    Text("官方车模")
                } footer: {
                    Text("车模由极核官方 App 车模库提供，首次使用会下载并缓存到本机。所选车模同时用于车辆首页与骑行记录 3D 回放。")
                }
            }
            .navigationTitle("3D 车模")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func row(_ model: ReplayVehicleCatalog.Model) -> some View {
        Button {
            choose(model)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.label)
                    Text("\(model.series) · \(model.finish) · \(model.sizeText)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 8)
                status(for: model)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(pendingID != nil)
    }

    @ViewBuilder
    private func status(for model: ReplayVehicleCatalog.Model) -> some View {
        if pendingID == model.id {
            ProgressView()
        } else if selection == model.id {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Theme.brand)
        } else if ReplayVehicleStore.cachedFile(for: model) != nil {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 16))
                .foregroundStyle(Theme.tertiary)
        } else {
            Image(systemName: "icloud.and.arrow.down")
                .font(.system(size: 16))
                .foregroundStyle(Theme.tertiary)
        }
    }

    private func choose(_ model: ReplayVehicleCatalog.Model) {
        // 已缓存：立即生效。未缓存：先选中（界面马上切），文件后台下完再刷新。
        ReplayVehicleStore.select(model)
        selection = model.id
        guard ReplayVehicleStore.cachedFile(for: model) == nil else {
            dismiss()
            return
        }
        pendingID = model.id
        Task {
            _ = await ReplayVehicleStore.file(for: model)
            await MainActor.run {
                pendingID = nil
                dismiss()
            }
        }
    }
}
