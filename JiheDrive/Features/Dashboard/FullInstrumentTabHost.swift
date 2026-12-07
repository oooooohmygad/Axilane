#if AXILANE_FULL_RUNTIME
import SwiftUI

/// Only the full upstream page is mounted in this generated integration build.
/// CarPlay is the original host view, not a duplicate instrument implementation.
@MainActor
struct FullInstrumentTabHost: View {
    @Environment(\.activeMainTab) private var activeMainTab
    @State private var showingCarPlay = false
    @State private var projectionConflict = false
    var body: some View {
        FullInstrumentRuntimeLink(hostVisible: activeMainTab == .mirror && !showingCarPlay) {
            guard ProjectionSessionGate.shared.owner == nil ||
                  ProjectionSessionGate.shared.owner == .carPlay else {
                projectionConflict = true
                return
            }
            showingCarPlay = true
        }
        .padding(.bottom, 76)
        .sheet(isPresented: $showingCarPlay) {
            VStack(spacing: 0) {
                HStack {
                    Text("CarPlay").font(.headline)
                    Spacer()
                    Button("完成") { showingCarPlay = false }
                }.padding()
                MirrorView()
            }.background(BentoTokens.canvas)
        }
        .alert("请先停止原生仪表投屏", isPresented: $projectionConflict) {
            Button("确定", role: .cancel) {}
        } message: {
            Text("等待当前投屏连接释放后再进入 CarPlay。")
        }
    }
}
#endif
