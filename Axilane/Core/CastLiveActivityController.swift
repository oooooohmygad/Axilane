import ActivityKit
import Foundation

#if !WIDGET_EXTENSION
enum CastLiveActivityController {
    private static var lastPushKey = ""
    private static var startedAt: Date?

    /// 保活循环：投屏中每 15s 原样续期一次（只刷新 staleDate，不改内容）。
    /// App 被清理 → 循环随进程死亡 → staleDate（30s）过期后系统把活动标 stale，
    /// Widget 端 isStale 显示「投屏已断开」，不再误报投屏中。
    private static var keepAliveTask: Task<Void, Never>?
    private static let renewInterval: TimeInterval = 15
    private static let staleAfter: TimeInterval = 30

    static func sync(hasVideo: Bool, running: Bool, dashboard: Bool, sizeText: String) {
        let work = {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let live = hasVideo && running
            if !live {
                lastPushKey = ""
                startedAt = nil
                stopKeepAlive()
                for activity in Activity<CastActivityAttributes>.activities {
                    Task { await activity.end(nil, dismissalPolicy: .immediate) }
                }
                return
            }
            if startedAt == nil { startedAt = Date() }
            let detail = dashboard ? "本机 + 仪表" : "本机 CarPlay"
            let title = dashboard ? "仪表投屏中" : "CarPlay 投屏中"
            let size = sizeText.isEmpty ? "CarPlay" : sizeText
            let key = "\(detail)|\(size)"
            let state = CastActivityAttributes.ContentState(
                title: title,
                detail: detail,
                sizeText: size,
                dashboard: dashboard,
                startedAt: startedAt ?? Date()
            )
            let content = ActivityContent(
                state: state,
                staleDate: Date().addingTimeInterval(staleAfter)
            )
            if let activity = Activity<CastActivityAttributes>.activities.first {
                guard key != lastPushKey else { return }
                lastPushKey = key
                Task { await activity.update(content) }
            } else {
                lastPushKey = key
                let attributes = CastActivityAttributes(sessionID: "carplay")
                _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
            }
            startKeepAlive()
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    /// 活动存在期间周期续期 staleDate；内容去重只挡「内容更新」，不挡续期。
    private static func startKeepAlive() {
        guard keepAliveTask == nil else { return }
        keepAliveTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(renewInterval * 1_000_000_000))
                guard !Task.isCancelled else { break }
                guard let activity = Activity<CastActivityAttributes>.activities.first else { break }
                let renewed = ActivityContent(
                    state: activity.content.state,
                    staleDate: Date().addingTimeInterval(staleAfter)
                )
                await activity.update(renewed)
            }
        }
    }

    private static func stopKeepAlive() {
        keepAliveTask?.cancel()
        keepAliveTask = nil
    }
}
#endif
