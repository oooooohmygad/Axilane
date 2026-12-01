import SwiftUI
import UIKit

/// 捐赠 / 合作配置。
/// - alipayURL：支付宝收款码解码 URL，点击直跳转账页。
/// - douyinURL：抖音主页分享链接（v.douyin.com/… 或 www.douyin.com/user/…），
///   填入后「合作伙伴」点击直达主页；留空则复制抖音号并提示搜索。
/// - 微信赞赏 / 抖音合作码均无公开跳转协议，页内展示二维码，保存后到对应 App 扫码识别。
enum DonateConfig {
    static let alipayURL = "https://qr.alipay.com/fkx11615ev4yznfkzz6fff4"
    static let douyinURL = ""
    static let douyinID = "JBTing_"
    static let douyinName = "蒋不听_"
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
                        Text("请开发者喝杯咖啡 · 微信 / 抖音 / 支付宝")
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

    private var alipayReady: Bool {
        let url = DonateConfig.alipayURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return url.lowercased().hasPrefix("http")
    }
    private var douyinReady: Bool {
        let url = DonateConfig.douyinURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return url.lowercased().hasPrefix("http")
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    header
                    payRow
                    partnerSection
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
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(Color(hex: 0xF97316))
                .frame(width: 70, height: 70)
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
        .padding(.vertical, 4)
    }

    // MARK: 一行两入口：微信赞赏码（圆） + 支付宝（圆按钮，点击直跳）

    private var payRow: some View {
        HStack(spacing: 12) {
            // 微信赞赏：星芒赞赏码圆形展示，点按保存/分享
            AppleCard(padding: 12) {
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "weixin")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(hex: 0x22C55E))
                        Text("微信赞赏")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.label)
                        Spacer(minLength: 0)
                    }
                    Button {
                        if let image = UIImage(named: "DonateWechatQR") {
                            shareItem = image
                        }
                    } label: {
                        Image("DonateWechatQR")
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(width: 120, height: 120)
                            .background(Color(hex: 0x111111), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
                    }
                    .buttonStyle(PressableStyle(scale: 0.95, brightness: 0))
                    .accessibilityLabel("微信赞赏码，点按保存或分享")
                    Text("微信扫一扫 · 长按识别")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }

            // 支付宝：圆形入口按钮，收款码 universal link 点击直跳转账页
            AppleCard(padding: 12) {
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "b.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(hex: 0x1677FF))
                        Text("支付宝")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.label)
                        Spacer(minLength: 0)
                    }
                    Button {
                        openAlipay()
                    } label: {
                        ZStack {
                            Circle().fill(LinearGradient(
                                colors: [Color(hex: 0x1677FF), Color(hex: 0x0F5FD6)],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                            VStack(spacing: 3) {
                                Image(systemName: "b.circle")
                                    .font(.system(size: 34, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text("点击直跳")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }
                        .frame(width: 120, height: 120)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
                    }
                    .buttonStyle(PressableStyle(scale: 0.95, brightness: 0))
                    .accessibilityLabel("打开支付宝转账")
                    Text("装了支付宝直达转账页")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func openAlipay() {
        let url = DonateConfig.alipayURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard alipayReady, let link = URL(string: url) else { return }
        // 收款码 universal link：装了支付宝直跳转账页，没装进浏览器
        UIApplication.shared.open(link)
    }

    // MARK: 合作 / 共创伙伴（抖音小圆图标）

    private var partnerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("合作 / 共创伙伴")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 4)

            AppleCard(padding: 14) {
                Button {
                    openDouyin()
                } label: {
                    HStack(spacing: 12) {
                        Image("DonateDouyinQR")
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(width: 40, height: 40)
                            .background(Color(hex: 0x111111), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("抖音 · @\(DonateConfig.douyinName)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.label)
                            Text(douyinReady
                                 ? "合作共创内容 · 点按直达主页"
                                 : "抖音号：\(DonateConfig.douyinID) · 点按复制去抖音搜索")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: douyinReady ? "arrow.up.right" : "doc.on.doc")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(copied ? Theme.green : Theme.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.97, brightness: 0))
            }
        }
    }

    private func openDouyin() {
        if douyinReady {
            let url = DonateConfig.douyinURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if let link = URL(string: url) {
                UIApplication.shared.open(link)
                return
            }
        }
        UIPasteboard.general.string = DonateConfig.douyinID
        copied = true
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            copied = false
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
