import SwiftUI
#if AXILANE_FULL_RUNTIME
import AxilaneInstrumentRuntime
#endif

/// Axilane-owned entry rows. The host retains the single sheet route and its order.
struct AxilaneAuthorRewardEntry: View {
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "heart")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(BentoTokens.actionInk)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("赞赏作者").font(.system(size: 17)).foregroundStyle(Theme.label)
                    Text("自愿支持 · 微信赞赏").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 14)
        }
        .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
    }
}

#if AXILANE_FULL_RUNTIME
struct AxilaneDiagnosticLogsEntry: View {
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(BentoTokens.actionInk)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("诊断日志")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.label)
                    Text("仪表投屏 · 查看、脱敏与导出")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 14)
        }
        .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
    }
}

struct AxilaneDiagnosticLogsSheet: View {
    @EnvironmentObject private var instrumentRuntime: SharedInstrumentDeviceRuntime
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            if let session = instrumentRuntime.session {
                AxilaneInstrumentDiagnosticLogs(session: session)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .toolbar { ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { onClose() }
                    } }
            }
        }
        .presentationDetents([.large])
    }
}
#endif
