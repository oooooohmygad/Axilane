import SwiftUI
#if AXILANE_FULL_RUNTIME
import AxilaneInstrumentRuntime
#endif

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var appearance: AppearanceStore
    @EnvironmentObject private var seatLinkage: SeatLinkageStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.activeMainTab) private var activeMainTab
    #if AXILANE_FULL_RUNTIME
    @EnvironmentObject private var instrumentRuntime: SharedInstrumentDeviceRuntime
    #endif

    /// 多个弹层收成一个。iOS 17 在滚动页上叠多个 sheet，点进去会把整页点死。
    private enum PageSheet: Identifiable {
        case signin, update, disclaimer, authorReward
        #if AXILANE_FULL_RUNTIME
        case diagnosticLogs
        #endif
        var id: Self { self }
    }
    @State private var pageSheet: PageSheet?
    /// 调试模式（全局）：开启后投屏/蓝牙等模块才写日志文件；右上角瓢虫图标直达
    @ObservedObject private var debugMode = DebugModeStore.shared
    @StateObject private var signin = SigninStore()
    @StateObject private var profileStore = UserProfileStore()

    var body: some View {
        VStack(spacing: 0) {
            LargeTitle("我的") {
                HStack(spacing: 10) {
                    debugModeButton
                    appearanceMenu
                }
            }
            .padding(.horizontal, Theme.page)
            .padding(.top, 8)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    accountCard
                    SigninPanel(store: signin, onMore: { pageSheet = .signin })
                    settingsGroup
                    logoutButton
                        .padding(.top, 16)
                }
                .padding(.horizontal, Theme.page)
                .padding(.top, 8)
                .padding(.bottom, 118)
            }
        }
        .animation(nil, value: appearance.resolvedScheme)
        .task(id: activeMainTab) {
            guard activeMainTab == .settings else { return }
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, activeMainTab == .settings else { return }
            async let sign: Void = signin.refresh()
            async let profile: Void = profileStore.refresh()
            _ = await (sign, profile)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, activeMainTab == .settings else { return }
            Task { await signin.refresh() }
        }
        .sheet(item: $pageSheet) { item in
            switch item {
            case .signin:
                SigninDetailSheet()
                    .environmentObject(signin)
            case .update:
                UpdateSheet()
                    .environmentObject(AppUpdateService.shared)
            case .disclaimer:
                DisclaimerSheet()
            case .authorReward:
                AuthorRewardSheet()
            #if AXILANE_FULL_RUNTIME
            case .diagnosticLogs:
                NavigationStack {
                    if let session = instrumentRuntime.session {
                        AxilaneInstrumentDiagnosticLogs(session: session)
                            .toolbar { ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { pageSheet = nil }
                            } }
                    }
                }
            #endif
            }
        }
    }

    // MARK: - 调试模式 / 外观（右上角图标切换）

    /// 调试模式：开启后投屏/蓝牙等模块才写日志文件；图标高亮表示已开
    private var debugModeButton: some View {
        Button {
            let turningOn = !debugMode.isEnabled
            debugMode.isEnabled.toggle()
            if !turningOn {
                DeviceBLEManager.shared.clearLogs()
            }
            MirrorLogStore.append(turningOn ? "调试模式已开启：全部日志开始落盘"
                                            : "调试模式已关闭：全部日志停止落盘")
        } label: {
            Text(debugMode.isEnabled ? "调试开" : "调试")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(debugMode.isEnabled ? BentoTokens.coloredInk : Theme.secondary)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    debugMode.isEnabled ? BentoTokens.accentFill : Theme.surfaceAlt,
                    in: Capsule()
                )
        }
        .buttonStyle(PressableStyle(scale: 0.9, brightness: 0))
        .accessibilityLabel(debugMode.isEnabled ? "调试模式已开，点按关闭" : "调试模式已关，点按开启")
    }

    /// 外观切换：右上角图标显示当前模式，点开菜单三选（跟随系统/浅色/深色）
    private var appearanceMenu: some View {
        Menu {
            ForEach(AppAppearance.allCases) { mode in
                Button {
                    appearance.mode = mode
                } label: {
                    if appearance.mode == mode {
                        Label(mode.title, systemImage: "checkmark")
                    } else {
                        Label(mode.title, systemImage: mode.icon)
                    }
                }
            }
        } label: {
            Image(systemName: appearance.mode.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(BentoTokens.actionInk)
                .frame(width: 36, height: 36)
                .background(Theme.surfaceAlt, in: Circle())
        }
        .accessibilityLabel("外观：\(appearance.mode.title)")
    }

    // MARK: - 3D 模型

    /// 当前选中车辆的坐垫联动开关（按 VIN 记忆，切车互不影响）
    private var seatLinkBinding: Binding<Bool> {
        Binding(
            get: { seatLinkage.isLinked(vin: model.selectedVehicle?.vinNo) },
            set: { seatLinkage.setLinked($0, vin: model.selectedVehicle?.vinNo) }
        )
    }

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "cube.transparent.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(BentoTokens.actionInk)
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text("坐垫联动")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.label)
                    Text(vehicleName)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }

                Spacer(minLength: 6)

                Toggle("", isOn: seatLinkBinding)
                    .labelsHidden()
                    .tint(BentoTokens.accentFill)
            }

            Text(linkHint)
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 14)
    }

    /// 功能行合并分组卡：坐垫联动 / 版本更新 / 免责声明，
    /// 行与行之间只放细分隔线，不再各自成卡、卡间留间隔
    private var settingsGroup: some View {
        AppleCard(padding: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)) {
            VStack(spacing: 0) {
                modelSection
                HairLine()
                #if AXILANE_FULL_RUNTIME
                diagnosticLogsSection
                HairLine()
                #endif
                UpdateEntryCard { pageSheet = .update }
                HairLine()
                disclaimerSection
                HairLine()
                authorRewardSection
            }
        }
    }

    private var vehicleName: String {
        let linked = seatLinkage.isLinked(vin: model.selectedVehicle?.vinNo)
        let name = model.selectedVehicle?.name ?? "当前车辆"
        return "\(name) · 联动\(linked ? "开" : "关")"
    }

    private var linkHint: String {
        seatLinkage.isLinked(vin: model.selectedVehicle?.vinNo)
            ? "真实坐垫开合时，主页与 3D 看车的模型坐垫同步跟动。"
            : "已关闭：模型坐垫不跟随真实坐垫，仅 3D 看车内手动开关时才会动。"
    }

    // MARK: - 调试与日志
    #if AXILANE_FULL_RUNTIME
    private var diagnosticLogsSection: some View {
        Button {
            instrumentRuntime.ensureSession()
            pageSheet = .diagnosticLogs
        } label: {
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
    #endif

    // MARK: - 账号

    private var accountCard: some View {
        let profile = profileStore.profile
        return AppleCard {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    avatarView(profile)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile?.nickName.isEmpty == false ? profile!.nickName : "极核骑手")
                            .font(Theme.headline)
                            .foregroundStyle(Theme.label)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(profileSubtitle(profile))
                            .font(Theme.footnote)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)

                    StatusPill(text: "已登录", color: Theme.green)
                }

                HairLine()

                HStack(spacing: 0) {
                    accountStat(title: "积分", value: profile.map { "\($0.score)" } ?? "--", unit: nil)
                    accountDivider
                    accountStat(title: "帖子", value: profile.map { "\($0.postsNum)" } ?? "--", unit: nil)
                    accountDivider
                    accountStat(title: "粉丝", value: profile.map { "\($0.fansNum)" } ?? "--", unit: nil)
                    accountDivider
                    accountStat(title: "获赞", value: profile.map { "\($0.likeTimes)" } ?? "--", unit: nil)
                }
            }
        }
    }

    private func avatarView(_ profile: UserProfileStore.Profile?) -> some View {
        ZStack {
            Circle()
                .fill(BentoAccent.lavender.fill.opacity(0.22))
            if let url = profile?.avatarURL {
                CachedRemoteImage(url: url, contentMode: .fill)
                    .clipShape(Circle())
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(BentoTokens.actionInk)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(Circle())
    }

    private func profileSubtitle(_ profile: UserProfileStore.Profile?) -> String {
        if let profile {
            if !profile.signature.isEmpty { return profile.signature }
            if !profile.userShowId.isEmpty { return "ID \(profile.userShowId)" }
            if !profile.userId.isEmpty { return "UID \(profile.userId)" }
        }
        return ZeehoClient.shared.userId.map { "UID \($0)" } ?? "未获取到 UID"
    }

    private func accountStat(title: String, value: String, unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(Theme.caption)
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit {
                    Text(unit)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accountDivider: some View {
        Rectangle()
            .fill(Theme.separator)
            .frame(width: 0.5, height: 28)
            .padding(.horizontal, 10)
    }

    private var logoutButton: some View {
        Button {
            withAnimation(Motion.spring) {
                model.logout()
            }
        } label: {
            Text("退出登录")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.red)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
                        .fill(Theme.surface)
                )
                .shadow(color: Theme.cardShadow, radius: 24, x: 0, y: 4)
        }
        .buttonStyle(PressableStyle(scale: 0.99, brightness: 0))
    }

    private var authorRewardSection: some View {
        Button { pageSheet = .authorReward } label: {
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

    // MARK: - 免责声明

    /// 免责声明入口行（并进 settingsGroup 分组卡；登录页也能打开全文）
    private var disclaimerSection: some View {
        Button {
            pageSheet = .disclaimer
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(BentoTokens.actionInk)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("免责声明")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.label)
                    Text("项目性质 · 账号风险与使用规范")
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
