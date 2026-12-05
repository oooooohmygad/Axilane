import Foundation

/// 社区任务：发帖 → 点赞 → 分享 → 删帖
/// 发帖只允许每天一发；今日已发过就不再 create。
///
/// 闸门规则（2026-12-03 重构，修「发帖成功但帖子永远删不掉」）：
/// - 旧版发帖成功就立刻 markDone 落全链闸门，之后查帖/点赞/分享/删帖任何一步失败
///   都不会再有重试机会——帖子永久残留；
/// - 现在拆成两道闸：「发帖闸」由服务端事实兜住（今天已有帖子就不补发），
///   「全链闸」只在删帖成功后落；中途任何失败都不落闸，下次刷新自动补跑删帖链；
/// - 删帖目标只认内容匹配任务文案的帖子，绝不碰用户手动发的其他内容；
///   主链成功后顺带清理历史残留的同文案旧帖（每天最多 5 条）。
enum CommunityTask {
    private static let base = "/v1.0/social/cfmotoserversocial"
    private static let mine = "/v1.0/mine/cfmotoservermine"
    private static let lock = CommunityTaskLock()

    // MARK: - 自动任务偏好（App / 小组件共用，只用 Foundation）

    private static let autoEnabledKey = "jihe.task.auto.enabled"
    private static let postContentKey = "jihe.task.post.content"
    /// 未自定义时的兜底文案
    static let defaultPostContent = "生尽欢，死无憾。"

    /// 自动任务总开关：自动补签 + 社区任务自动执行。默认开启（对齐历史行为：签到一直随刷新自动补）。
    static var autoEnabled: Bool {
        get { UserDefaults.standard.object(forKey: autoEnabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoEnabledKey) }
    }

    /// 实际发帖内容：自定义优先，为空回落默认
    static var postContent: String {
        let saved = UserDefaults.standard.string(forKey: postContentKey) ?? ""
        let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultPostContent : trimmed
    }

    /// 保存自定义帖子内容；空文本视为清除自定义
    static func setPostContent(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: postContentKey)
        } else {
            UserDefaults.standard.set(trimmed, forKey: postContentKey)
        }
    }

    /// 清除自定义，恢复默认文案
    static func resetPostContent() {
        UserDefaults.standard.removeObject(forKey: postContentKey)
    }

    static func todayKey() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    static func isDoneToday(userId: String?) -> Bool {
        guard let userId, !userId.isEmpty else { return false }
        let key = markKey(userId)
        if UserDefaults.standard.bool(forKey: key) { return true }
        return UserDefaults(suiteName: WidgetSnapshot.suiteName)?.bool(forKey: key) ?? false
    }

    static func markDone(userId: String) {
        let key = markKey(userId)
        UserDefaults.standard.set(true, forKey: key)
        let defaults = UserDefaults(suiteName: WidgetSnapshot.suiteName)
        defaults?.set(true, forKey: key)
        defaults?.synchronize()
    }

    /// 今日社区是否完成：全链完成标记 → 积分已齐且今日无任务帖残留。
    /// 「今天发过帖」不再当完成——发帖成功但删帖没走完的帖子要靠后续触发补删。
    static func resolveDone(userId: String) async -> Bool {
        if isDoneToday(userId: userId) { return true }
        if await doneFromIntegral(userId: userId) {
            if await findTaskPost(userId: userId) == nil {
                markDone(userId: userId)
                return true
            }
            // 有残留任务帖：不放行，让后续触发补跑删帖链
            return false
        }
        return false
    }

    static func dayKey(_ raw: String) -> String? {
        let normalized = raw
            .replacingOccurrences(of: ".", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        guard let match = normalized.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression) else {
            return nil
        }
        return String(normalized[match])
    }

    private static func markKey(_ userId: String) -> String {
        "jihe.community.done.\(userId).\(todayKey())"
    }

    struct Result: Sendable {
        var success: Bool
        var summary: String
    }

    /// 今日任务帖定位结果。
    /// 点赞/分享用 postId；删帖用 articleId（mineArticleInfo 列表项里两者是不同字段，
    /// 拿 postId 去删会「找不到文章」——参考小程序 articleIdOf 实锤）。
    struct TaskPost {
        let postId: String
        let articleId: String
    }

    /// 点赞/分享的 ID：postId 优先（参考 postIdOf）
    private static func postID(_ item: [String: Any]) -> String? {
        for key in ["postId", "postid", "uuid", "tuuid", "id", "articleId", "articleID"] {
            let text = "\(item[key] ?? "")".trimmingCharacters(in: .whitespaces)
            if !text.isEmpty, text != "<null>" { return text }
        }
        return nil
    }

    /// 删帖的 ID：articleId 优先（参考 articleIdOf 的顺序），缺失回落 postId
    private static func deleteID(_ item: [String: Any]) -> String? {
        for key in ["articleId", "articleID", "tuuid", "uuid", "postId", "postid", "id"] {
            let text = "\(item[key] ?? "")".trimmingCharacters(in: .whitespaces)
            if !text.isEmpty, text != "<null>" { return text }
        }
        return nil
    }

    /// 从一条列表项/发帖响应提取任务帖（postId + articleId 成对）
    private static func taskPost(from item: [String: Any]) -> TaskPost? {
        guard let postId = postID(item) else { return nil }
        return TaskPost(postId: postId, articleId: deleteID(item) ?? postId)
    }

    /// 发帖响应 data 解析（对齐小程序 postIdOf(firstArticle(create.data))）：
    /// 数组取第一条，单对象直接用
    private static func taskPost(fromAny data: Any?) -> TaskPost? {
        if let arr = data as? [[String: Any]] {
            return arr.first.flatMap { taskPost(from: $0) }
        }
        if let map = data as? [String: Any] {
            return taskPost(from: map)
        }
        return nil
    }

    static func run(userId: String) async -> Result {
        await lock.run {
            await runLocked(userId: userId)
        }
    }

    private static func runLocked(userId: String) async -> Result {
        if isDoneToday(userId: userId) {
            return Result(success: true, summary: "今日社区已完成")
        }
        var steps: [String] = []
        do {
            // 先查今天的任务帖，再决定要不要发
            var task: TaskPost? = await findTaskPost(userId: userId)
            if task == nil {
                if await anyPostToday(userId: userId) {
                    // 今天已有帖子但不是任务文案（用户手动发的）：不补发也不清理，视为完成
                    markDone(userId: userId)
                    return Result(success: true, summary: "今日已有帖子")
                }
                let create = try await ZeehoClient.shared.post(
                    "\(base)/commonArticle",
                    body: ["postcontent": postContent]
                )
                let createCode = ZeehoClient.codeString(create["code"])
                let createMsg = "\(create["msg"] ?? create["message"] ?? "")"
                let createOK = createCode == "10000"
                let createAlready = createMsg.contains("重复")
                    || createMsg.contains("上限")
                    || createMsg.contains("已发")
                    || createMsg.contains("已完成")
                    || createMsg.contains("频繁")
                    || createMsg.contains("过多")
                    || createMsg.contains("次数")
                steps.append(createOK ? "发帖:OK" : (createAlready ? "发帖:已做" : "发帖:FAIL"))
                if createAlready {
                    // 服务端判今日不能再发且没有本任务帖：没东西可清理，视为完成
                    markDone(userId: userId)
                    return Result(success: true, summary: steps.joined(separator: " | "))
                }
                guard createOK else {
                    // 发帖失败：不落闸门，下次刷新重试
                    return Result(success: false, summary: steps.joined(separator: " | "))
                }
                // 发帖响应 data 里就带帖子 ID（参考小程序 postIdOf(create.data) 实锤），
                // 「我的文章」列表有索引延迟，只在响应拿不到 ID 时才轮询列表
                if let created = taskPost(fromAny: create["data"]) {
                    task = created
                } else {
                    task = await waitForTaskPost(userId: userId)
                }
            }

            guard let post = task else {
                // 帖子发了但列表迟迟查不到：不落闸门，下次刷新补跑点赞/分享/删帖
                steps.append("查帖:未找到")
                return Result(success: false, summary: steps.joined(separator: " | "))
            }

            try await Task.sleep(nanoseconds: 300_000_000)
            let liked = await likePost(post.postId)
            steps.append(liked ? "点赞:OK" : "点赞:FAIL")

            try await Task.sleep(nanoseconds: 300_000_000)
            let shared = await sharePost(post.postId)
            steps.append(shared ? "分享:OK" : "分享:FAIL")

            try await Task.sleep(nanoseconds: 300_000_000)
            let deleted = await deletePost(post.articleId)
            steps.append(deleted ? "删除:OK" : "删除:FAIL")

            guard liked, shared, deleted else {
                return Result(success: false, summary: steps.joined(separator: " | "))
            }
            markDone(userId: userId)
            await sweepLeftovers(userId: userId)
            return Result(success: true, summary: steps.joined(separator: " | "))
        } catch {
            steps.append(error.localizedDescription)
            return Result(success: false, summary: steps.joined(separator: " | "))
        }
    }

    // MARK: - 帖子定位

    /// 帖子正文文本：字段名按小程序实锤 postcontent 优先
    private static func postText(_ item: [String: Any]) -> String {
        "\(item["postcontent"] ?? item["content"] ?? item["postContent"] ?? "")"
    }

    /// 「我的文章」里定位今天的任务帖（删帖目标只认它），两级匹配：
    /// - 严格：createDate 是今天 + 内容含任务文案；
    /// - 宽松（参考小程序 postIdOf：mineArticles 列表第一条直接取 ID，不看日期）：
    ///   列表里第一条内容含任务文案的也认——服务端日期字段名/格式没实锤过，
    ///   旧版只认日期导致查帖永远落空、点赞/分享/删帖整链没跑（实测「只能完成发帖」）。
    /// 内容仍必须匹配任务文案，不会碰用户手动发的其他帖子。
    static func findTaskPost(userId: String) async -> TaskPost? {
        guard let res = try? await ZeehoClient.shared.get(
            "\(base)/community/mineArticleInfo",
            query: ["userId": userId, "page": "1", "pageSize": "10"]
        ) else { return nil }
        let items = articleList(res["data"])
        for item in items {
            let when = "\(item["createDate"] ?? item["createTime"] ?? item["updateDate"] ?? "")"
            guard dayKey(when) == todayKey() else { continue }
            guard postText(item).contains(postContent) else { continue }
            return taskPost(from: item)
        }
        // 宽松回落：日期字段对不上时，内容含任务文案的也认（列表默认按时间倒序，第一条就是刚发的）
        for item in items {
            guard postText(item).contains(postContent) else { continue }
            return taskPost(from: item)
        }
        return nil
    }

    /// 社区动态兜底（参考小程序 feed + ownPostId）：
    /// 我的动态里拿不到 ID 时，从 feed 按 userId + 内容文案找自己的帖子。
    private static func feedTaskPost(userId: String) async -> TaskPost? {
        guard let res = try? await ZeehoClient.shared.get(
            "\(base)/community/qbTzInfoNewV2",
            query: ["page": "1", "pageSize": "20", "postModule": "2", "slidingType": "1"]
        ) else { return nil }
        for item in articleList(res["data"]) {
            let uid = "\(item["userId"] ?? item["createBy"] ?? item["uid"] ?? "")"
            guard uid == userId else { continue }
            guard postText(item).contains(postContent) else { continue }
            return taskPost(from: item)
        }
        return nil
    }

    /// 发帖后列表索引有延迟：500ms/1s/2s 三次重查（我的动态 → 社区动态两级都试）
    private static func waitForTaskPost(userId: String) async -> TaskPost? {
        let delays: [UInt64] = [500_000_000, 1_000_000_000, 2_000_000_000]
        for delay in delays {
            try? await Task.sleep(nanoseconds: delay)
            if let post = await findTaskPost(userId: userId) { return post }
            if let post = await feedTaskPost(userId: userId) { return post }
        }
        return nil
    }

    /// 今天是否已有任何帖子（含手动发的）：有就不补发任务帖
    static func anyPostToday(userId: String) async -> Bool {
        guard let res = try? await ZeehoClient.shared.get(
            "\(base)/community/mineArticleInfo",
            query: ["userId": userId, "page": "1", "pageSize": "10"]
        ) else { return false }
        return articleList(res["data"]).contains { item in
            let when = "\(item["createDate"] ?? item["createTime"] ?? item["updateDate"] ?? "")"
            return dayKey(when) == todayKey()
        }
    }

    /// 历史残留清理：内容匹配任务文案的旧帖（每天最多清 5 条，best effort）
    private static func sweepLeftovers(userId: String) async {
        guard let res = try? await ZeehoClient.shared.get(
            "\(base)/community/mineArticleInfo",
            query: ["userId": userId, "page": "1", "pageSize": "30"]
        ) else { return }
        var removed = 0
        for item in articleList(res["data"]) {
            guard removed < 5 else { break }
            let text = "\(item["postcontent"] ?? item["content"] ?? item["postContent"] ?? "")"
            guard text.contains(postContent) else { continue }
            let when = "\(item["createDate"] ?? item["createTime"] ?? item["updateDate"] ?? "")"
            guard dayKey(when) != todayKey() else { continue }  // 今天的已在主链处理
            guard let post = taskPost(from: item) else { continue }
            if await deletePost(post.articleId) {
                removed += 1
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
    }

    private static func accepted(_ res: [String: Any], already: [String]) -> Bool {
        let code = ZeehoClient.codeString(res["code"])
        if code == "10000" { return true }
        let message = "\(res["message"] ?? res["msg"] ?? "")"
        return already.contains(where: { message.contains($0) })
    }

    /// 点赞：postId + kindFlag 0；失败再带 tuuid。
    private static func likePost(_ articleId: String) async -> Bool {
        let already = ["已点", "重复", "已赞"]
        if let res = try? await ZeehoClient.shared.post(
            "\(base)/socialCommu/likeFavoriteInfo",
            body: ["postId": articleId, "kindFlag": "0"]
        ), accepted(res, already: already) {
            return true
        }
        if let res = try? await ZeehoClient.shared.post(
            "\(base)/socialCommu/likeFavoriteInfo",
            body: ["postId": articleId, "tuuid": articleId, "kindFlag": "0"]
        ), accepted(res, already: already) {
            return true
        }
        return false
    }

    /// 分享计数 PUT 带 `{}` body（参考小程序实锤，空 body 服务端会拒），再打积分接口。
    private static func sharePost(_ postId: String) async -> Bool {
        let already = ["已分享", "重复", "上限"]
        let share = try? await ZeehoClient.shared.put("\(base)/article/share/\(postId)", body: [:])
        let shareOK = share.map { accepted($0, already: already) } ?? false
        let bonus = try? await ZeehoClient.shared.get("\(mine)/integral/adjustByShare")
        let bonusOK = bonus.map { accepted($0, already: already + ["分享"]) } ?? false
        return shareOK || bonusOK
    }

    /// 删帖：postType=0 才是普通帖子；=1 是活动帖，网关判 30121 permit error（参考小程序实锤）
    private static func deletePost(_ articleId: String) async -> Bool {
        let already = ["已删", "不存在", "找不到"]
        if let res = try? await ZeehoClient.shared.delete(
            "\(base)/commonArticle/deleteArticle",
            query: ["articleId": articleId, "postType": "0"]
        ), accepted(res, already: already) {
            return true
        }
        return false
    }

    /// 列表解析对齐小程序 asList/firstArticle：data 可能是数组、{list}/{records}/{rows}/{result}
    /// 包一层，甚至只有一条记录时直接回单个帖子对象（小程序 firstArticle 的兜底行为）
    private static func articleList(_ data: Any?) -> [[String: Any]] {
        if let arr = data as? [[String: Any]] { return arr }
        if let map = data as? [String: Any] {
            for key in ["list", "records", "rows", "data", "result"] {
                if let arr = map[key] as? [[String: Any]] { return arr }
            }
            if postID(map) != nil { return [map] }  // 单对象兜底：能取到 ID 就当一条记录
        }
        return []
    }

    // MARK: - 积分层面判定

    static func doneFromIntegral(userId: String) async -> Bool {
        guard let res = try? await ZeehoClient.shared.get(
            "\(mine)/integral/getByUserId",
            query: ["userId": userId, "page": "1", "pageSize": "30"]
        ) else { return false }
        let list = integralList(res["data"])
        let today = todayKey()
        var post = false, like = false, share = false
        for item in list {
            let name = "\(item["name"] ?? item["integralName"] ?? item["ruleName"] ?? item["title"] ?? "")"
            let remarks = "\(item["remarks"] ?? "")"
            let when = "\(item["createDate"] ?? item["updateDate"] ?? item["createTime"] ?? "")"
            let key = dayKey(when)
            let todayHit = key == today || (quotaFull(remarks) && (key == nil || key == today))
            // 只认今天的积分记录：旧版这条不加日期过滤，历史「社区任务」记录会让任务永远判已完成
            guard todayHit else { continue }
            if (name + remarks).contains("社区任务") { return true }
            if name.contains("发帖") || name.contains("帖子") || name.contains("发布") { post = true }
            else if name.contains("点赞") { like = true }
            else if name.contains("分享") { share = true }
        }
        // 三类都齐才算完成（参考小程序同款判定）：post || (like && share) 会把
        // 「发帖成功但分享失败」误判成完成，分享分没领到就落闸
        return post && like && share
    }

    /// remarks 形如「每日上限1次  (1/1)」表示今日额度已用完
    private static func quotaFull(_ remarks: String) -> Bool {
        guard let match = remarks.range(of: #"\(\s*(\d+)\s*/\s*(\d+)\s*\)"#, options: .regularExpression) else {
            return false
        }
        let inner = String(remarks[match]).filter { $0.isNumber || $0 == "/" }
        let parts = inner.split(separator: "/")
        guard parts.count == 2, let used = Int(parts[0]), let cap = Int(parts[1]), cap > 0 else {
            return false
        }
        return used >= cap
    }

    private static func integralList(_ data: Any?) -> [[String: Any]] {
        if let list = data as? [[String: Any]] { return list }
        guard let map = data as? [String: Any] else { return [] }
        if let list = map["list"] as? [[String: Any]] { return list }
        for value in map.values {
            guard let list = value as? [[String: Any]], let first = list.first else { continue }
            if first["integralNumber"] != nil || first["remarks"] != nil || first["integralType"] != nil {
                return list
            }
        }
        return []
    }
}

/// 串行执行发帖，避免小组件刷新和页面同步同时 create
private actor CommunityTaskLock {
    func run(_ body: @Sendable () async -> CommunityTask.Result) async -> CommunityTask.Result {
        await body()
    }
}
