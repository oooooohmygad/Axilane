import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import UIKit

/// 系统画中画悬浮窗：CarPlay 实时画面挂到 AVSampleBufferDisplayLayer，
/// 经 AVPictureInPictureController 变成系统悬浮窗——可拖动、可缩放、
/// 悬浮在任意 App 之上，离开 App / 锁屏都能继续。
/// 注意：画中画是系统窗口，只能观看，无法在其中触控（系统限制）。
final class CPVideoSurface: NSObject {
    let displayLayer = AVSampleBufferDisplayLayer()
    private(set) var lastFrame = -1
    /// AVPictureInPictureController 要求显示层挂在窗口内的视图上，
    /// 否则 isPictureInPicturePossible 永远为 false（画中画「未实现」的根因）。
    /// 这里把层挂到一个屏幕外的 2×2 宿主视图上。
    private var hostView: UIView?

    var hasPicture: Bool { lastFrame >= 0 }

    /// 把显示层挂到 key window 的屏外宿主视图（主线程调用）。
    func attachToWindowIfNeeded() {
        guard hostView == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow
            ?? scenes.first?.keyWindow
            ?? scenes.flatMap({ $0.windows }).first
        guard let window else { return }
        let host = UIView(frame: CGRect(x: -4, y: -4, width: 2, height: 2))
        host.isUserInteractionEnabled = false
        host.layer.addSublayer(displayLayer)
        displayLayer.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
        window.addSubview(host)
        hostView = host
    }

    func enqueue(pixelBuffer: CVPixelBuffer, frame: Int) {
        guard frame != lastFrame else { return }
        lastFrame = frame
        var sampleBuffer: CMSampleBuffer?
        var format: CMFormatDescription?
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: CMTime(seconds: ProcessInfo.processInfo.systemUptime,
                                          preferredTimescale: 1_000),
            decodeTimeStamp: .invalid)
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &format) == noErr, let format else { return }
        let status = CMSampleBufferCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sample = sampleBuffer else { return }
        displayLayer.enqueue(sample)
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
    }

    func reset() {
        lastFrame = -1
        displayLayer.flush()
    }
}

/// 画中画控制器 + 喂帧循环。必须在用户手势调用栈里调用 start()。
final class CPPictureInPicture: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate {
    let surface = CPVideoSurface()
    private var controller: AVPictureInPictureController?
    private(set) var isActive = false
    /// 推帧开关：startFeed 后每个新解码帧经 frameAvailable 推入显示层
    private var feeding = false
    /// 合并令牌：主队列里已有待处理推帧时不再排队（去抖，速率跟随解码帧率）
    private var pushPending = false
    /// 就绪观察（对齐 CarWithin CarPlayPictureInPicture：绝不阻塞等待）
    private var possibleObservation: NSKeyValueObservation?
    private var pendingStart = false
    private var startDeadline: DispatchWorkItem?

    var onLog: ((String) -> Void)?
    var onStopped: (() -> Void)?
    /// 画中画窗的播放/暂停按钮 → 控制 CarPlay 媒体（true=播放 false=暂停）
    var onMediaCommand: ((_ play: Bool) -> Void)?
    /// 帧来源（推帧时在主队列调用）：返回最新解码帧与递增帧号。
    var frameProvider: (() -> (buffer: CVPixelBuffer, frame: Int)?)?

    override init() {
        super.init()
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            onLog?("此系统不支持画中画")
            return
        }
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: surface.displayLayer,
            playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.requiresLinearPlayback = true
        // 允许回后台时自动从内联画面切画中画（无需用户手势）
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = self
        self.controller = controller
        // 就绪即驱动挂起的启动请求（系统允许 / 首帧渲染两个时机都监听）
        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in self?.startIfReady() }
        }
        if #available(iOS 17.4, *) {
            NotificationCenter.default.addObserver(self, selector: #selector(displayReadinessChanged),
                name: .AVSampleBufferDisplayLayerReadyForDisplayDidChange, object: surface.displayLayer)
        }
    }

    @objc private func displayReadinessChanged() {
        DispatchQueue.main.async { [weak self] in self?.startIfReady() }
    }

    private func startIfReady() {
        guard pendingStart, let controller, controller.isPictureInPicturePossible else { return }
        pendingStart = false
        cancelStartDeadline()
        controller.startPictureInPicture()
    }

    private func setStartDeadline(after delay: TimeInterval, message: String) {
        cancelStartDeadline()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pendingStart else { return }
            self.pendingStart = false
            self.onLog?(message)
        }
        startDeadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelStartDeadline() {
        startDeadline?.cancel()
        startDeadline = nil
    }

    /// 有解码画面后开启推帧（画中画就绪的前提）。
    /// 不用 CADisplayLink：回后台主线程 runloop 挂起、display link 停摆，画面冻结——
    /// 改由转码器解码回调经 frameAvailable 推帧（GCD 主队列后台仍会执行，对齐 CarWithin）。
    func startFeed() {
        guard !feeding else { return }
        feeding = true
        DispatchQueue.main.async { [weak self] in
            // 显示层必须已挂在窗口上，PiP 才可能启动
            self?.surface.attachToWindowIfNeeded()
        }
    }

    func stopFeed() {
        feeding = false
    }

    /// 转码器每收到一个新解码帧回调一次（解码线程）。合并去抖后推最新帧入显示层。
    func frameAvailable() {
        guard feeding, !pushPending else { return }
        pushPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pushPending = false
            guard self.feeding, let snapshot = self.frameProvider?() else { return }
            self.surface.enqueue(pixelBuffer: snapshot.buffer, frame: snapshot.frame)
        }
    }

    /// 启动画中画悬浮窗（返回是否已接受请求）。
    /// 就绪时立即启动；未就绪挂起请求由 KVO/就绪通知驱动，绝不阻塞主线程——
    /// 之前主线程 run loop 自旋 2 秒等就绪，切后台时与系统转场叠加直接卡死数秒。
    func start() -> Bool {
        guard let controller else {
            onLog?("此系统不支持画中画")
            return false
        }
        prepareAudioSession()
        if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
            return true
        }
        pendingStart = true
        setStartDeadline(after: 6, message: "画中画未就绪：系统尚未允许启动或首帧未渲染")
        return true
    }

    func stop() {
        pendingStart = false
        cancelStartDeadline()
        controller?.stopPictureInPicture()
        stopFeed()
        surface.reset()
    }

    /// 无声也要有播放类音频会话，画中画才能在离开 App 后保持。
    private func prepareAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    // MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

    /// 画中画窗内的播放/暂停按钮：暂停 = 停止喂数（画面冻结在最后一帧），恢复 = 继续实时流
    private var playbackPaused = false

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    setPlaying playing: Bool) {
        // 窗内按钮转发给 CarPlay（媒体播放/暂停），画面保持实时
        onMediaCommand?(playing)
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        playbackPaused
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

extension CPPictureInPicture: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isActive = true
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isActive = false
        onStopped?()
    }
}
