import Foundation
import AVFoundation
import MediaPlayer
import UIKit

// MARK: - 手势与动作（对齐春风修改版的映射语义）

/// 车把方向 + 手势组合。方向来自音量键 ±1（▲=音量+ / ▼=音量-）。
enum CPHandlebarGesture: String, CaseIterable {
    case tapUp = "▲单击"
    case tapDown = "▼单击"
    case doubleUp = "▲双击"
    case doubleDown = "▼双击"
    case holdUp = "▲长按"
    case holdDown = "▼长按"
}

/// 手势最终要发给 CarPlay 的操作。
enum CPHandlebarAction: String, CaseIterable {
    case none = "无"
    case nextItem = "下一项"
    case previousItem = "上一项"
    case select = "选择（确认）"
    case home = "主页"
    case back = "返回"
    case playPause = "播放/暂停"
    case nextTrack = "下一曲"
    case previousTrack = "上一曲"
    case siri = "Siri"

    var title: String { rawValue }
}

// MARK: - 持久化设置

enum CPHandlebarSettings {
    static let enabledKey = "mirror.handlebar.enabled"
    static let lockOnlyKey = "mirror.handlebar.lockOnly"
    static let targetVolumeKey = "mirror.handlebar.targetVolume"
    static let doubleTapMsKey = "mirror.handlebar.doubleTapMs"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
    /// 只在锁屏（App 后台）时接管音量键；关闭后前台也接管。
    static var lockOnly: Bool {
        get {
            let defaults = UserDefaults.standard
            guard defaults.object(forKey: lockOnlyKey) != nil else { return true }
            return defaults.bool(forKey: lockOnlyKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: lockOnlyKey) }
    }
    /// 手势判定后把音量拨回的目标值（0…1）。
    static var targetVolume: Float {
        get {
            let defaults = UserDefaults.standard
            guard defaults.object(forKey: targetVolumeKey) != nil else { return 0.5 }
            return min(1, max(0, defaults.float(forKey: targetVolumeKey)))
        }
        set { UserDefaults.standard.set(newValue, forKey: targetVolumeKey) }
    }
    /// 双击判定窗口，毫秒。
    static var doubleTapMs: Int {
        get {
            let defaults = UserDefaults.standard
            let value = defaults.integer(forKey: doubleTapMsKey)
            return value > 0 ? value : 300
        }
        set { UserDefaults.standard.set(newValue, forKey: doubleTapMsKey) }
    }

    /// 默认映射：▲▼单击切换菜单、▲双击确认、▼双击主页，长按给返回/播放暂停。
    static func action(for gesture: CPHandlebarGesture) -> CPHandlebarAction {
        switch gesture {
        case .tapUp: return .nextItem
        case .tapDown: return .previousItem
        case .doubleUp: return .select
        case .doubleDown: return .home
        case .holdUp: return .back
        case .holdDown: return .playPause
        }
    }
}

// MARK: - 音量键探测 + 手势判定

/// 通过 AVAudioSession.outputVolume 的 KVO 捕获音量键事件（车机把车把按键
/// 映射成 iPhone 音量键是前提，见设置页说明），判定单击/双击/长按后回调。
/// 每次判定后用 MPVolumeView 内嵌 UISlider 把音量拨回目标值，避免音量条跑满。
final class CPHandlebarProbe {

    private let session = AVAudioSession.sharedInstance()
    private let lock = NSLock()
    private var observation: NSKeyValueObservation?
    private var volumeView: MPVolumeView?
    private var slider: UISlider?
    private var restoring = false
    private var lastVolume: Float = 0
    private var lastPressDirection = 0
    private var lastPressTime: TimeInterval = 0
    private var pressCount = 0
    private var singleTimer: Timer?
    private var doubleTimer: Timer?
    private var running = false

    var onGesture: ((CPHandlebarGesture) -> Void)?
    var onLog: ((String) -> Void)?

    /// 音量变化的最小可感知步进（iOS 通常 1/16 = 0.0625）。
    private let volumeStepThreshold: Float = 0.02
    /// 双击确认后再等多久判定长按（防止长按先误触发双击）。
    private let holdConfirmMs: Int = 160
    /// 音量回拨后忽略自触发 KVO 的窗口。
    private let restoreGuardMs: Int = 400

    func start() {
        lock.lock()
        guard !running else { lock.unlock(); return }
        running = true
        lastVolume = session.outputVolume
        lastPressDirection = 0
        pressCount = 0
        lock.unlock()

        ensureVolumeView()
        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            DispatchQueue.main.async { self?.handleVolume(value) }
        }
        onLog?("已启用：目标音量 \(Int(CPHandlebarSettings.targetVolume * 100))%，双击窗口 \(CPHandlebarSettings.doubleTapMs)ms，锁屏才生效=\(CPHandlebarSettings.lockOnly)")
    }

    func stop() {
        lock.lock()
        running = false
        lock.unlock()
        observation?.invalidate()
        observation = nil
        singleTimer?.invalidate()
        singleTimer = nil
        doubleTimer?.invalidate()
        doubleTimer = nil
        onLog?("已停用")
    }

    /// 设置变更（目标音量/双击窗口/锁屏策略）后调用，立即刷新日志描述。
    func refreshSettings() {
        guard running else { return }
        onLog?("设置已更新：目标音量 \(Int(CPHandlebarSettings.targetVolume * 100))%，双击窗口 \(CPHandlebarSettings.doubleTapMs)ms，锁屏才生效=\(CPHandlebarSettings.lockOnly)")
    }

    // MARK: 音量视图与回拨

    private func ensureVolumeView() {
        guard volumeView == nil else { return }
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.showsRouteButton = false
        view.showsVolumeSlider = true
        volumeView = view
        slider = findSlider(in: view)
        if slider == nil {
            onLog?("警告：未在 MPVolumeView 中找到 UISlider，音量回拨不可用（手势判定仍可用）")
        }
    }

    private func findSlider(in view: UIView) -> UISlider? {
        for subview in view.subviews {
            if let found = subview as? UISlider { return found }
            if let found = findSlider(in: subview) { return found }
        }
        return nil
    }

    private func restoreVolume() {
        guard let slider else { return }
        restoring = true
        slider.value = CPHandlebarSettings.targetVolume
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(restoreGuardMs) / 1000) { [weak self] in
            guard let self else { return }
            self.restoring = false
            self.lastVolume = self.session.outputVolume
        }
    }

    // MARK: 手势判定

    private func handleVolume(_ newValue: Float) {
        lock.lock()
        guard running else { lock.unlock(); return }
        lock.unlock()

        // 锁屏策略：App 前台时不接管，音量键保持系统原义。
        if CPHandlebarSettings.lockOnly && UIApplication.shared.applicationState == .active {
            lastVolume = newValue
            return
        }
        if restoring {
            lastVolume = newValue
            return
        }

        let delta = newValue - lastVolume
        let previous = lastVolume
        lastVolume = newValue
        guard abs(delta) >= volumeStepThreshold else { return }
        let direction = delta > 0 ? 1 : -1

        onLog?("音量 \(String(format: "%.3f", previous)) → \(String(format: "%.3f", newValue))，方向 \(direction == 1 ? "▲" : "▼")")

        let now = Date().timeIntervalSince1970
        let gapMs = (now - lastPressTime) * 1000

        if direction == lastPressDirection, gapMs > 0, gapMs <= Double(CPHandlebarSettings.doubleTapMs) {
            // 第二次同方向：取消单击，改等长按确认窗口
            if pressCount == 1 {
                singleTimer?.invalidate()
                singleTimer = nil
                pressCount = 2
                lastPressTime = now
                onLog?("双击窗口内第 2 次，等待长按确认 \(holdConfirmMs)ms")
                doubleTimer?.invalidate()
                doubleTimer = Timer.scheduledTimer(withTimeInterval: Double(holdConfirmMs) / 1000, repeats: false) { [weak self] _ in
                    self?.fire(gesture: direction == 1 ? .doubleUp : .doubleDown)
                }
                restoreVolume()
                return
            }
            // 第三次及以后：长按，取消待触发的双击
            if pressCount >= 2 {
                doubleTimer?.invalidate()
                doubleTimer = nil
                pressCount = 3
                lastPressTime = now
                onLog?("连续第 3 次同方向，判定长按")
                fire(gesture: direction == 1 ? .holdUp : .holdDown)
                restoreVolume()
                return
            }
        }

        // 新的一次按下
        singleTimer?.invalidate()
        doubleTimer?.invalidate()
        singleTimer = nil
        doubleTimer = nil
        pressCount = 1
        lastPressDirection = direction
        lastPressTime = now
        let captured = direction
        onLog?("首次按下，等待双击窗口 \(CPHandlebarSettings.doubleTapMs)ms")
        singleTimer = Timer.scheduledTimer(withTimeInterval: Double(CPHandlebarSettings.doubleTapMs) / 1000, repeats: false) { [weak self] _ in
            self?.fire(gesture: captured == 1 ? .tapUp : .tapDown)
        }
        restoreVolume()
    }

    private func fire(gesture: CPHandlebarGesture) {
        pressCount = 0
        lastPressDirection = 0
        onLog?("判定手势：\(gesture.rawValue)")
        onGesture?(gesture)
    }
}
