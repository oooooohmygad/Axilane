import ActivityKit
import Foundation

#if !WIDGET_EXTENSION
enum CastLiveActivityController {
    private static var lastPushKey = ""
    private static var startedAt: Date?

    static func sync(hasVideo: Bool, running: Bool, dashboard: Bool, sizeText: String) {
        let work = {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let live = hasVideo && running
            if !live {
                lastPushKey = ""
                startedAt = nil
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
            let stale = Date().addingTimeInterval(8 * 3600)
            let content = ActivityContent(state: state, staleDate: stale)
            if let activity = Activity<CastActivityAttributes>.activities.first {
                guard key != lastPushKey else { return }
                lastPushKey = key
                Task { await activity.update(content) }
            } else {
                lastPushKey = key
                let attributes = CastActivityAttributes(sessionID: "carplay")
                _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
            }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}
#endif
