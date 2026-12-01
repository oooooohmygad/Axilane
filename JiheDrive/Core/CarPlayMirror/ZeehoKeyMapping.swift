import Foundation

// MARK: - 按键动作（对齐 CPMirrorController 的 CarPlay 分发能力）

/// 极核把件按键最终要发给 CarPlay 的操作。
/// 分发端在 CPMirrorController.performZeehoKeyAction：
/// 旋钮上/下走 pressWheel(±1)，主页/返回/确认走 pressKnob，媒体键走 pressMedia。
enum ZeehoKeyAction: String, CaseIterable, Codable, Sendable {
    case none
    case home
    case back
    case select
    case knobPrevious
    case knobNext
    case previous
    case next
    case playPause
    case siri
    /// 打开 CarPlay 主屏「车辆按钮」对应的 App 内车辆信息页（requestUI 同款效果）。
    case vehiclePage

    var title: String {
        switch self {
        case .none: "无动作（关闭）"
        case .home: "CarPlay 主页"
        case .back: "返回 / 退出仪表"
        case .select: "确认"
        case .knobPrevious: "上一项 / 菜单上移"
        case .knobNext: "下一项 / 菜单下移"
        case .previous: "上一曲"
        case .next: "下一曲"
        case .playPause: "播放 / 暂停音乐"
        case .siri: "唤醒 Siri"
        case .vehiclePage: "打开车辆信息页"
        }
    }

    var shortLabel: String {
        switch self {
        case .none: "无"
        case .home: "主页"
        case .back: "返回"
        case .select: "确认"
        case .knobPrevious: "上移"
        case .knobNext: "下移"
        case .previous: "上一曲"
        case .next: "下一曲"
        case .playPause: "播/停"
        case .siri: "Siri"
        case .vehiclePage: "车辆页"
        }
    }
}

// MARK: - 键位配置（UserDefaults 持久化）

struct ZeehoKeyMapConfig: Equatable, Codable, Sendable {
    private static let storageKey = "mirror.zeehoKeyMapConfig"

    /// 极核把件只有上/下/SET/BACK + `*` 自定义键。
    /// `*` 短按默认给车辆信息页——这是仪表上唯一能用按键唤起的 App 内页面。
    var customShort: ZeehoKeyAction = .vehiclePage
    var customDouble: ZeehoKeyAction = .playPause
    var customLong: ZeehoKeyAction = .siri
    var upAction: ZeehoKeyAction = .knobPrevious
    var downAction: ZeehoKeyAction = .knobNext
    var setAction: ZeehoKeyAction = .select
    var backAction: ZeehoKeyAction = .back

    static let defaults = ZeehoKeyMapConfig()

    static func load(defaults: UserDefaults = .standard) -> ZeehoKeyMapConfig {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(ZeehoKeyMapConfig.self, from: data) else {
            return .defaults
        }
        return decoded
    }

    func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    var summaryText: String {
        if customDouble == .none {
            return "* 短按·\(customShort.shortLabel) · 长按·\(customLong.shortLabel)"
        }
        return "* 双击·\(customDouble.shortLabel)"
    }
}

// MARK: - 手势状态机

/// 极核（EasyConnect / CarbitLink）物理把件按键手势状态机（移植自 gyqworld/ZYNPG_JH，AGPL-3.0）。
/// 按键事件来自 PXC 控制通道 `0x10350`（code+type）与媒体通道 `0x20` 屏幕事件（0x0412/0x0414）：
/// - 上(`0x1050`) / 下(`0x1051`)：按下即发 + 0.4s 后每 0.15s 连发（上限 30 次）；
/// - SET(`0x1070`)：确认；
/// - BACK(`0x0414`)：返回，带 0.55s 松开回声抑制（仪表重发回声不产生第二次动作）；
/// - `*` 自定义键(`0x1030`)：短按 / 双击（0.28s 窗口）/ 长按 0.45s 各自映射动作。
final class ZeehoKeyTranslator: @unchecked Sendable {
    private let queue = DispatchQueue(label: "jihedrive.zeeho.key-translator")
    private var keyMap: ZeehoKeyMapConfig
    private let echoWindow: TimeInterval
    /// 回调存 var 以支持构造后配置：consumer 侧必须用 let 持有 translator
    /// （lazy var 首次访问的惰性初始化线程不安全，两个按键通道并发首触会崩）
    private var onAction: ((ZeehoKeyAction) -> Void)?
    private var onLog: ((String) -> Void)?
    private var pendingSystemKeyEcho: (key: Int16, at: TimeInterval)?
    private var pendingSwitchFrontEcho: TimeInterval?
    // 上/下键长按连发定时器
    private var heldRepeatCode: Int?
    private var repeatTimer: DispatchSourceTimer?
    private var repeatCount = 0
    // `*` 自定义键 (0x1030)：短按 / 长按 / 可选双击
    private var customLeftDown = false
    private var customLeftLongFired = false
    private var customLeftLongWork: DispatchWorkItem?
    private var customLeftSingleTapWork: DispatchWorkItem?

    private static let repeatDelay: TimeInterval = 0.40
    private static let repeatInterval: TimeInterval = 0.15
    private static let maximumRepeatCount = 30
    private static let customLeftLongDelay: TimeInterval = 0.45
    private static let doubleTapWindow: TimeInterval = 0.28

    init(keyMap: ZeehoKeyMapConfig = .defaults, echoWindow: TimeInterval = 0.55,
         onAction: ((ZeehoKeyAction) -> Void)? = nil, onLog: ((String) -> Void)? = nil) {
        self.keyMap = keyMap
        self.echoWindow = echoWindow
        self.onAction = onAction
        self.onLog = onLog
    }

    func updateKeyMap(_ newMap: ZeehoKeyMapConfig) {
        queue.async { [weak self] in self?.keyMap = newMap }
    }

    /// 构造后配置回调（线程安全）；动作/日志经 translator 串行队列生效
    func configure(onAction: ((ZeehoKeyAction) -> Void)?, onLog: ((String) -> Void)?) {
        queue.async { [weak self] in
            self?.onAction = onAction
            self?.onLog = onLog
        }
    }

    func handle(_ event: ZeehoMirrorLink.KeyEvent, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        queue.async { [weak self] in self?.process(event, now: now) }
    }

    func reset() {
        queue.async { [weak self] in self?.resetState() }
    }

    deinit {
        repeatTimer?.cancel()
        repeatTimer = nil
        customLeftLongWork?.cancel()
        customLeftLongWork = nil
        customLeftSingleTapWork?.cancel()
        customLeftSingleTapWork = nil
    }

    private func resetState() {
        stopRepeatTimer()
        customLeftDown = false
        customLeftLongFired = false
        customLeftLongWork?.cancel()
        customLeftLongWork = nil
        customLeftSingleTapWork?.cancel()
        customLeftSingleTapWork = nil
        pendingSystemKeyEcho = nil
        pendingSwitchFrontEcho = nil
    }

    private func process(_ event: ZeehoMirrorLink.KeyEvent, now: TimeInterval) {
        switch event {
        case let .pxcButton(code, type):
            handlePXCButton(code: code, type: type)
        case let .systemKey(keyValue):
            let hexValue = String(format: "0x%04X", UInt16(bitPattern: keyValue))
            if let pending = pendingSystemKeyEcho, pending.key == keyValue,
               now - pending.at <= echoWindow {
                pendingSystemKeyEcho = nil
                onLog?("极核系统键 \(hexValue) 已抑制配对松开回声")
                return
            }
            pendingSystemKeyEcho = (keyValue, now)
            if let mapped = mapSystemKey(keyValue) {
                onLog?("极核系统键 \(hexValue) → \(mapped.title)")
                onAction?(mapped)
            } else {
                onLog?("极核未知系统键 \(hexValue)（\(keyValue)）")
            }
        case .switchFront:
            if let pendingAt = pendingSwitchFrontEcho, now - pendingAt <= echoWindow {
                pendingSwitchFrontEcho = nil
                onLog?("极核切回前台 (0x10490) 已抑制配对松开回声")
                return
            }
            pendingSwitchFrontEcho = now
            onLog?("极核切回前台 (0x10490) → \(ZeehoKeyAction.home.title)")
            onAction?(.home)
        }
    }

    private func handlePXCButton(code: Int, type: Int) {
        if code == 0x1030 {
            handleCustomLeftButton(type: type)
            return
        }
        let hexCode = String(format: "0x%04X", code)
        if type == 0 {
            if heldRepeatCode == code {
                stopRepeatTimer()
            }
            onLog?("极核按键松开 \(hexCode)（type=0）")
            return
        }
        guard type == 2 || type == 1 else {
            onLog?("极核按键事件 \(hexCode)（type=\(type)）未触发控制")
            return
        }
        if code == 0x1050 || code == 0x1051 {
            guard let mapped = mapPXCButton(code) else {
                onLog?("极核按键按下 \(hexCode) → 无动作")
                return
            }
            onLog?("极核按键按下 \(hexCode) → \(mapped.title)")
            onAction?(mapped)
            if mapped == .knobPrevious || mapped == .knobNext {
                startRepeatTimer(code: code, action: mapped)
            }
            return
        }
        if let direction = repeatableDirection(for: code) {
            onLog?("极核按键按下 \(hexCode) → \(direction.title)")
            onAction?(direction)
            startRepeatTimer(code: code, action: direction)
            return
        }
        if let mapped = mapPXCButton(code) {
            onLog?("极核按键按下 \(hexCode) → \(mapped.title)")
            onAction?(mapped)
        } else {
            onLog?("极核按键按下 \(hexCode) 暂无对应 CarPlay 动作")
        }
    }

    private func handleCustomLeftButton(type: Int) {
        if type == 0 {
            customLeftLongWork?.cancel()
            customLeftLongWork = nil
            guard customLeftDown else {
                onLog?("极核 * 键松开 0x1030（type=0）")
                return
            }
            customLeftDown = false
            if customLeftLongFired {
                customLeftLongFired = false
                onLog?("极核 * 键松开 0x1030（type=0）")
                return
            }
            guard keyMap.customDouble != .none else {
                if keyMap.customShort != .none {
                    onLog?("极核 * 键短按 0x1030 → \(keyMap.customShort.title)")
                    onAction?(keyMap.customShort)
                } else {
                    onLog?("极核 * 键短按 0x1030 → 无动作")
                }
                return
            }
            // 双击窗口内等第二次按下；超时才按短按处理
            customLeftSingleTapWork?.cancel()
            let singleTap = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.customLeftSingleTapWork = nil
                if self.keyMap.customShort != .none {
                    self.onLog?("极核 * 键短按 0x1030 → \(self.keyMap.customShort.title)")
                    self.onAction?(self.keyMap.customShort)
                } else {
                    self.onLog?("极核 * 键短按 0x1030 → 无动作")
                }
            }
            customLeftSingleTapWork = singleTap
            queue.asyncAfter(deadline: .now() + Self.doubleTapWindow, execute: singleTap)
            return
        }
        guard type == 2 || type == 1 else {
            onLog?("极核 * 键事件 0x1030（type=\(type)）未触发控制")
            return
        }
        guard !customLeftDown else { return }
        customLeftDown = true
        if let pendingSingleTap = customLeftSingleTapWork, keyMap.customDouble != .none {
            pendingSingleTap.cancel()
            customLeftSingleTapWork = nil
            customLeftLongFired = true
            onLog?("极核 * 键双击 0x1030 → \(keyMap.customDouble.title)")
            onAction?(keyMap.customDouble)
            return
        }
        customLeftLongFired = false
        customLeftLongWork?.cancel()
        let longPress = DispatchWorkItem { [weak self] in
            guard let self, self.customLeftDown else { return }
            self.customLeftLongFired = true
            self.customLeftLongWork = nil
            if self.keyMap.customLong != .none {
                self.onLog?("极核 * 键长按 0x1030 → \(self.keyMap.customLong.title)")
                self.onAction?(self.keyMap.customLong)
            } else {
                self.onLog?("极核 * 键长按 0x1030 → 无动作")
            }
        }
        customLeftLongWork = longPress
        queue.asyncAfter(deadline: .now() + Self.customLeftLongDelay, execute: longPress)
    }

    private func startRepeatTimer(code: Int, action: ZeehoKeyAction) {
        stopRepeatTimer()
        heldRepeatCode = code
        repeatCount = 0
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.repeatDelay, repeating: Self.repeatInterval)
        timer.setEventHandler { [weak self] in
            guard let self, self.heldRepeatCode == code else { return }
            self.repeatCount += 1
            if self.repeatCount > Self.maximumRepeatCount {
                self.stopRepeatTimer()
                return
            }
            if self.repeatCount == 1 {
                self.onLog?(String(format: "极核按键长按连发 0x%04X → %@", code, action.title))
            }
            self.onAction?(action)
        }
        repeatTimer = timer
        timer.resume()
    }

    private func stopRepeatTimer() {
        repeatTimer?.cancel()
        repeatTimer = nil
        heldRepeatCode = nil
        repeatCount = 0
    }

    private func repeatableDirection(for code: Int) -> ZeehoKeyAction? {
        switch code {
        case 0x1090: .knobPrevious
        case 0x1091: .knobNext
        default: nil
        }
    }

    private func mapPXCButton(_ code: Int) -> ZeehoKeyAction? {
        switch code {
        case 0x1050: keyMap.upAction
        case 0x1051: keyMap.downAction
        case 0x1070: keyMap.setAction
        case 0x1060: .select
        case 0x1010, 0x1040, 0x1080: .home
        case 0x1020: .back
        // 真机的 BACK / HOME 走 0x20 系统键帧；局域网模拟器把 0x0414 / 0x0412 当 PXC 按键发，
        // 这里同样接住，否则模拟器上返回键毫无反应。
        case 0x0414: keyMap.backAction
        case 0x0412: .home
        case 0x1041: .next
        case 0x1042: .previous
        case 0x1043, 0x1047: .playPause
        default: nil
        }
    }

    private func mapSystemKey(_ keyValue: Int16) -> ZeehoKeyAction? {
        switch keyValue {
        case 0x0412: .home
        case 0x0414: keyMap.backAction
        default: nil
        }
    }
}
