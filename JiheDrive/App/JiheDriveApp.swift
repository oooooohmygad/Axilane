import SwiftUI
#if AXILANE_FULL_RUNTIME
import Darwin
#endif
import UserNotifications

@main
struct AxilaneApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        #if AXILANE_FULL_RUNTIME
        // Preserve the original instrument App startup protection against
        // socket peer disconnects; network APIs still report write errors.
        signal(SIGPIPE, SIG_IGN)
        #endif
        ResourceCache.bootstrap()
        UNUserNotificationCenter.current().delegate = NotificationGate.shared
        // 崩溃留痕：异常退出写 crash-report.txt，下次启动并入投屏日志
        MirrorCrashCatcher.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .background(BrandLaunchProbe().frame(width: 0, height: 0))
        }
    }
}

/// 方向门控：全 App 默认竖屏；CarPlay 全屏呈现期间放行横屏（由 fullscreen 开关切换）
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationMask: UIInterfaceOrientationMask = .portrait

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationMask
    }

    /// 后台下载把 App 唤醒来送事件：接住系统给的 completionHandler，
    /// 等 URLSession 的事件都送完（urlSessionDidFinishEvents）再回调，否则会被扣后台配额。
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        AppUpdateDownloader.backgroundCompletion = completionHandler
        AppUpdateDownloader.shared.attachBackgroundSession()
    }
}

/// 前台也弹出横幅，否则人在 App 里时新消息没提示
final class NotificationGate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationGate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge, .list]
    }
}
