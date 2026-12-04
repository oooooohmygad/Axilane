import Foundation
import SwiftUI

@MainActor
final class SigninStore: ObservableObject {
    @Published private(set) var info: SigninInfo?
    @Published private(set) var totalSignCount: Int?
    @Published private(set) var signedTodayByCount: Bool?
    @Published private(set) var loading = false
    @Published private(set) var signingIn = false
    @Published private(set) var communityRunning = false
    @Published private(set) var communityDone = false
    @Published var error: String?
    @Published private(set) var prizes: [SigninPrize] = []
    @Published private(set) var prizesLoading = false

    var signedToday: Bool {
        signedTodayByCount ?? info?.signedInToday ?? false
    }

    func applyWidgetSnap(_ snap: WidgetSnap) {
        signedTodayByCount = snap.signedToday
        communityDone = snap.communityDone
        if snap.totalSignCount > 0 {
            totalSignCount = snap.totalSignCount
        }
        if var current = info {
            if snap.continueDays > 0 { current.continueDays = snap.continueDays }
            info = current
        } else if snap.continueDays > 0 || snap.signedToday {
            info = SigninInfo(
                days: snap.totalSignCount,
                continueDays: snap.continueDays,
                lastTime: snap.signedToday ? CommunityTask.todayKey() : nil,
                scoreList: []
            )
        }
    }

    /// 小组件同步：复用车辆页已拉过的数据，不再打 list/homepage/胎压/今日骑行。
    func syncWidget(model: AppModel, ride: RideTrackService.RideExtra?) async {
        let snap = await WidgetLiveSync.refresh(
            existing: .init(
                vehicle: model.selectedVehicle,
                tire: model.tire,
                ride: ride,
                signedToday: signedToday,
                communityDone: communityDone,
                continueDays: info?.continueDays,
                totalSignCount: totalSignCount,
                todayScore: info?.todayRuleScore
            ),
            mode: .reuse
        )
        applyWidgetSnap(snap)
    }

    func refresh(allowAutoRun: Bool = true, force: Bool = false) async {
        guard ZeehoClient.shared.isLoggedIn else {
            info = nil
            totalSignCount = nil
            signedTodayByCount = nil
            communityDone = false
            return
        }
        loading = true
        error = nil
        defer { loading = false }

        let uid = ZeehoClient.shared.userId
        let cached = SigninDayCache.load()
        let cacheIsToday = cached?.date == CommunityTask.todayKey()

        if !force, cacheIsToday, let cached, cached.signed {
            applyCache(cached)
            communityDone = cached.communityDone || CommunityTask.isDoneToday(userId: uid)
            if communityDone, let uid, !uid.isEmpty {
                CommunityTask.markDone(userId: uid)
            }
            await runAutoTasksIfNeeded(allowed: allowAutoRun)
            return
        }

        if cacheIsToday, let cached {
            applyCache(cached)
            communityDone = cached.communityDone || CommunityTask.isDoneToday(userId: uid)
        }

        var parsed: SigninInfo?
        do {
            var res = try await H5Client.get("/cfmotoservermine/H5/signin/info")
            if ZeehoClient.codeString(res["code"]) != "10000" {
                res = try await H5Client.get("/cfmotoservermine/H5/signin")
            }
            if ZeehoClient.codeString(res["code"]) == "10000" {
                parsed = SigninInfo.parse(res["data"])
            } else {
                error = ZeehoClient.errorText(res) ?? "签到数据加载失败"
            }
        } catch {
            self.error = error.localizedDescription
        }

        info = parsed ?? info
        if let uid, !uid.isEmpty {
            if CommunityTask.isDoneToday(userId: uid) {
                communityDone = true
            } else if !communityDone {
                communityDone = await CommunityTask.resolveDone(userId: uid)
            }
        } else {
            communityDone = false
        }

        do {
            let countRes = try await ZeehoClient.shared.get(
                "/v1.0/mine/cfmotoservermine/signin/count"
            )
            if ZeehoClient.codeString(countRes["code"]) == "10000",
               let data = countRes["data"] as? [String: Any] {
                totalSignCount = Int("\(data["count"] ?? "")")
                signedTodayByCount = "\(data["signStatus"] ?? "")" == "1"
            }
        } catch {
            // count 失败不挡主面板
        }

        persistToday()
        await runAutoTasksIfNeeded(allowed: allowAutoRun)
    }

    private func applyCache(_ cached: SigninDayCache) {
        signedTodayByCount = cached.signed
        communityDone = cached.communityDone
        if cached.totalSignCount > 0 { totalSignCount = cached.totalSignCount }
        info = SigninInfo(
            days: cached.totalSignCount,
            continueDays: cached.continueDays,
            lastTime: cached.lastTime,
            scoreList: cached.scoreList
        )
    }

    private func persistToday() {
        SigninDayCache.save(
            SigninDayCache(
                date: CommunityTask.todayKey(),
                signed: signedToday,
                communityDone: communityDone,
                continueDays: info?.continueDays ?? 0,
                totalSignCount: totalSignCount ?? info?.days ?? 0,
                lastTime: info?.lastTime,
                todayScore: info?.todayRuleScore ?? 0,
                scoreList: info?.scoreList ?? []
            )
        )
        if signedToday { WidgetSnapshot.markSignedToday() }
        if communityDone, let uid = ZeehoClient.shared.userId, !uid.isEmpty {
            CommunityTask.markDone(userId: uid)
        }
    }

    /// 自动模式总入口：今日未签自动补签，社区未做自动执行。
    /// 所有前台刷新（车辆页 / 我的页 / 签到页）都会经过这里，内部闸门保证一天最多一次。
    func runAutoTasksIfNeeded() async {
        await runAutoTasksIfNeeded(allowed: true)
    }

    private func runAutoTasksIfNeeded(allowed: Bool) async {
        guard allowed, CommunityTask.autoEnabled, ZeehoClient.shared.isLoggedIn else { return }
        guard !signingIn, !communityRunning else { return }
        if !signedToday {
            await signInToday()
        }
        guard !communityRunning else { return }
        if !communityDone, ZeehoClient.shared.userId?.isEmpty == false {
            await runCommunity()
        }
    }

    func loadPrizes() async {
        prizesLoading = true
        defer { prizesLoading = false }
        var query = H5Client.mineQuery
        query["page"] = "1"
        query["pageSize"] = "20"
        guard let res = try? await H5Client.get("/cfmotoservermine/H5/signin/prizesDetail", query: query) else {
            return
        }
        let code = ZeehoClient.codeString(res["code"])
        guard code.isEmpty || code == "10000" else { return }
        prizes = SigninPrize.parse(res["data"])
    }

    func signInToday() async {
        guard !signingIn, !signedToday else { return }
        signingIn = true
        defer { signingIn = false }
        do {
            let res = try await H5Client.post("/cfmotoservermine/H5/signin")
            let code = ZeehoClient.codeString(res["code"])
            let message = "\(res["message"] ?? res["msg"] ?? "")"
            // 自动路径可能和小组件补签撞车：服务端说"已签/重复"也算成功，不弹错误
            let already = code == "repeatedly_operation"
                || message.contains("已签")
                || message.contains("重复")
            guard code == "10000" || already else {
                error = ZeehoClient.errorText(res) ?? "签到失败"
                return
            }
            signedTodayByCount = true
            if var current = info {
                current.lastTime = CommunityTask.todayKey()
                if current.continueDays <= 0 { current.continueDays = 1 }
                info = current
            } else {
                info = SigninInfo(
                    days: (totalSignCount ?? 0) + 1,
                    continueDays: 1,
                    lastTime: CommunityTask.todayKey(),
                    scoreList: []
                )
            }
            persistToday()
            await loadPrizes()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func runCommunity() async {
        guard !communityRunning, !communityDone else { return }
        guard let uid = ZeehoClient.shared.userId, !uid.isEmpty else {
            error = "缺少账号 ID，无法做社区任务"
            return
        }
        communityRunning = true
        defer { communityRunning = false }
        if CommunityTask.isDoneToday(userId: uid) {
            communityDone = true
            persistToday()
            return
        }
        let result = await CommunityTask.run(userId: uid)
        communityDone = result.success || CommunityTask.isDoneToday(userId: uid)
        persistToday()
        if !result.success {
            error = result.summary
        }
    }
}

/// 今日签到/社区状态本地闸。当天已签过就不再打 info/count。
struct SigninDayCache: Codable {
    var date: String
    var signed: Bool
    var communityDone: Bool
    var continueDays: Int
    var totalSignCount: Int
    var lastTime: String?
    var todayScore: Int
    var scoreList: [SigninScoreRule]

    private static let key = "signin.day.cache"

    static func load() -> SigninDayCache? {
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: key)
            ?? UserDefaults(suiteName: WidgetSnapshot.suiteName)?.data(forKey: key)
        guard let data else { return nil }
        return try? JSONDecoder().decode(SigninDayCache.self, from: data)
    }

    static func save(_ cache: SigninDayCache) {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        UserDefaults.standard.set(data, forKey: key)
        let group = UserDefaults(suiteName: WidgetSnapshot.suiteName)
        group?.set(data, forKey: key)
        if cache.signed { WidgetSnapshot.markSignedToday() }
    }
}
