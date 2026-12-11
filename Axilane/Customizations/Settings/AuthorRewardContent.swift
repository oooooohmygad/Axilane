import SwiftUI
import UIKit

/// Voluntary support only. No payment SDK, purchase requirement or external network request.
/// The owner-supplied image is an immutable local resource, not a generated QR.
struct AxilaneAuthorRewardContent: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetShell(title: "赞赏作者", subtitle: "自愿支持", onClose: { dismiss() }) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    AppleCard {
                        VStack(spacing: 14) {
                            Image(systemName: "heart")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundStyle(BentoTokens.actionInk)
                            Text("感谢支持 POLARIS")
                                .font(Theme.headline)
                                .foregroundStyle(Theme.label)
                            Text("赞赏完全自愿，不影响任何功能的使用。")
                                .font(Theme.footnote)
                                .foregroundStyle(Theme.secondary)
                                .multilineTextAlignment(.center)
                            if let reward = UIImage(named: "AuthorWeChatReward") {
                                Image(uiImage: reward)
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(maxWidth: 320)
                                    .accessibilityLabel("微信赞赏码")
                                Text("请使用微信扫一扫")
                                    .font(Theme.footnote)
                                    .foregroundStyle(Theme.secondary)
                            } else {
                                Text("微信赞赏码暂不可用")
                                    .font(Theme.footnote)
                                    .foregroundStyle(Theme.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, Theme.page)
                .padding(.bottom, 32)
            }
        }
        .sheetChrome(detents: [.large])
    }
}
