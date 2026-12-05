import SwiftUI

/// 达锂计量的专属页：主界面已经用保护板版式显示电量，这里只放握手进度和通信记录。
struct DLMeterDetailView: View {
    @ObservedObject var store: DLMeterStore

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                AppleCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("连接进度")
                            .font(Theme.headline)
                            .foregroundStyle(Theme.label)
                        Text(phaseText)
                            .font(.system(size: 14))
                            .foregroundStyle(store.phase == .ready ? Theme.green : Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let error = store.lastError, store.phase != .ready {
                            Text(error)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                AppleCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("通信记录")
                            .font(Theme.headline)
                            .foregroundStyle(Theme.label)
                        if store.logs.isEmpty {
                            Text("打开调试后，这里显示握手和读数记录。")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.tertiary)
                        } else {
                            ForEach(store.logs.indices, id: \.self) { index in
                                Text(store.logs[index])
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Theme.groupedBackground)
        .navigationTitle("达锂计量")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var phaseText: String {
        switch store.phase {
        case .idle: return "还没开始协商"
        case .handshaking: return "正在和服务器交换密钥，通过后才读电量"
        case .ready: return "密钥已就绪，正在读取实时数据"
        case .failed(let text): return text
        }
    }
}
