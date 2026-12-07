// Adapted from NinebotDashApp.swift at b0044cc011259a944f7d490f93c77542aedfb5b4.
// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Additional terms under GPLv3 Section 7: see upstream NOTICE.
// Modified for unofficial Axilane private evaluation, 2026-12-07.

#if AXILANE_FULL_RUNTIME && os(iOS)
import AppIntents

struct OpenAxilaneIntent: AppIntent {
    static var title: LocalizedStringResource = "打开 Axilane"
    static var description = IntentDescription("打开 Axilane，配合系统「快捷指令」实现上车自动拉起 App。")
    static var openAppWhenRun: Bool = true
#if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes = .foreground(.immediate)
#endif

    func perform() async throws -> some IntentResult {
        // Original behavior: foreground the app only. The authenticated host
        // mounts the configured runtime; its controller owns Wi-Fi/BLE auto-cast.
        .result()
    }
}
#endif
