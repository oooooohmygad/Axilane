import SwiftUI
import UIKit

/// 捐赠配置：支付宝直跳链接（收款码二维码解码出来的 URL，形如 https://qr.alipay.com/...）。
/// 填入后「支付宝」按钮直接拉起支付宝转账；留空则该入口显示待配置提示。
/// 微信赞赏无公开跳转协议，只能展示赞赏码图片（保存/分享后在微信里长按识别）。
enum DonateConfig {
    static let alipayURL = ""
    static let alipayHint = "把你的支付宝收款码链接（qr.alipay.com/…）发给开发者填入即可直跳"
}

// MARK: - 我的页入口卡

struct DonateEntryCard: View {
    let onOpen: () -> Void

    var body: some View {
        AppleCard(padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)) {
            Button {
                onOpen()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "heart.circle.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color(hex: 0xF97316))
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("支持开发者")
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.label)
                        Text("请开发者喝杯咖啡 · 微信赞赏 / 支付宝")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
        }
    }
}

// MARK: - 捐赠页

struct DonateView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var shareItem: UIImage?
    @State private var copied = false

    /// 支付宝链接是否已配置（未配置则按钮不可用，给提示）
    private var alipayReady: Bool {
        let url = DonateConfig.alipayURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return url.lowercased().hasPrefix("http")
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    header
                    wechatCard
                    alipayCard
                    thanks
                }
                .padding(.horizontal, Theme.page)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Theme.groupedBackground)
            .navigationTitle("支持开发者")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: Binding(get: { shareItem != nil }, set: { if !$0 { shareItem = nil } })) {
                if let shareItem {
                    ActivityShareSheet(items: [shareItem])
                }
            }
        }
    }

    // MARK: 头部

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Color(hex: 0xF97316))
                .frame(width: 74, height: 74)
                .background(
                    Circle().fill(LinearGradient(
                        colors: [Color(hex: 0xF97316).opacity(0.18), Color(hex: 0xF97316).opacity(0.05)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                )
            Text("请开发者喝杯咖啡")
                .font(Theme.title2)
                .foregroundStyle(Theme.label)
            Text("JiheDrive 无广告、无订阅、无内购，功能按你的反馈持续更新。\n你的赞赏是咖啡因，也是更新日志的燃料。")
                .font(Theme.footnote)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // MARK: 微信赞赏

    private var wechatCard: some View {
        AppleCard(padding: 16) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "weixin")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x22C55E))
                    Text("微信赞赏")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer(minLength: 0)
                }
                Image("DonateWechatQR")
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(width: 190, height: 190)
                    .padding(8)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                    )
                Text("微信「扫一扫」识别二维码，或在微信里长按图片赞赏")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    if let image = UIImage(named: "DonateWechatQR") {
                        shareItem = image
                    }
                } label: {
                    Label("保存 / 分享赞赏码", systemImage: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                }
                .buttonStyle(UpdateSecondaryStyle())
                Text("保存后在微信聊天里发送并长按，即可识别赞赏")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    // MARK: 支付宝

    private var alipayCard: some View {
        AppleCard(padding: 16) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "b.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x1677FF))
                    Text("支付宝")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.label)
                    Spacer(minLength: 0)
                    if copied {
                        Label("已复制", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.green)
                    }
                }
                if alipayReady {
                    Button {
                        let url = DonateConfig.alipayURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard let link = URL(string: url) else { return }
                        // 收款码 universal link：装了支付宝直跳转账页，没装进浏览器
                        UIApplication.shared.open(link)
                    } label: {
                        Label("打开支付宝转账", systemImage: "arrow.up.right")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                    .buttonStyle(UpdatePrimaryStyle())
                } else {
                    Text(DonateConfig.alipayHint)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("支付宝收款码支持直接跳转转账；链接由开发者在 DonateConfig.alipayURL 配置")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: 尾注

    private var thanks: some View {
        Text("每一杯咖啡都记在更新日志里 ☕️")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.tertiary)
            .frame(maxWidth: .infinity)
    }
}
