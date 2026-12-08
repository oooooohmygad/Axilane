import SwiftUI
#if AXILANE_FULL_RUNTIME
import AxilaneInstrumentRuntime
#endif

/// Axilane-owned entry rows. The host retains the single sheet route and its order.
struct AxilaneAuthorRewardEntry: View {
    let onOpen: () -> Void

    var body: some View {
        AppleProSettingsLink(title: "赞赏作者", subtitle: "自愿支持 · 微信赞赏",
                             symbol: "heart", accent: AppleProColors.action, action: onOpen)
    }
}

#if AXILANE_FULL_RUNTIME
struct AxilaneDiagnosticLogsEntry: View {
    let onOpen: () -> Void

    var body: some View {
        AppleProSettingsLink(title: "诊断日志", subtitle: "仪表投屏 · 查看、脱敏与导出",
                             symbol: "doc.text.magnifyingglass", action: onOpen)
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
