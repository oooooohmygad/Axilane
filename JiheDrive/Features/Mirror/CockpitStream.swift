import SwiftUI
import CoreLocation
import CoreVideo
import CoreImage

// MARK: - GPS 速度源（驾驶舱画面用）

/// 驾驶舱画面的速度来源：CLLocationManager 车速（m/s → km/h，低通平滑）。
/// 与 MirrorStore 的 Wi-Fi SSID 检测互相独立，各持各的 CLLocationManager 实例。
/// 委托回调本就落在主线程（CLLocationManager 在创建线程的主 runloop 派发），
/// 发布统一走 Task { @MainActor }，不加类级隔离以便控制器同步启停。
final class CockpitLocationSource: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = CockpitLocationSource()

    private let manager = CLLocationManager()
    private var active = false
    /// 上一帧速度（低通滤波用）：仪表数字跳动太生硬，0.35 权重平滑
    private var smoothedSpeed: Double = 0

    /// GPS 车速（km/h，≥0，已平滑）
    @Published private(set) var speedKmh: Double = 0
    /// 航向角（度，0 = 正北）
    @Published private(set) var heading: Double = 0
    /// 最近一次定位距今不超过 5 秒视为有效
    @Published private(set) var gpsFresh = false
    private var lastFixAt: TimeInterval = 0

    /// 信号失效判定：定位断流（隧道/冷启动）超过 5 秒即视为「等待 GPS」
    var gpsActive: Bool {
        gpsFresh && ProcessInfo.processInfo.systemUptime - lastFixAt < 5
    }

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
    }

    func start() {
        active = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    func stop() {
        active = false
        manager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.active else { return }
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                manager.startUpdatingLocation()
            default:
                self.gpsFresh = false
            }
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.lastFixAt = ProcessInfo.processInfo.systemUptime
            self.gpsFresh = true
            // 速度：负值（无效）钳到 0；km/h 换算后低通平滑
            let raw = max(0, latest.speed) * 3.6
            self.smoothedSpeed = self.smoothedSpeed * 0.65 + raw * 0.35
            // 低于 0.5 km/h 视为静止，数字不再抖动
            self.speedKmh = self.smoothedSpeed < 0.5 ? 0 : self.smoothedSpeed
            if latest.course >= 0 {
                self.heading = latest.course
            }
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {
        Task { @MainActor in
            self.gpsFresh = false
        }
    }
}

// MARK: - 驾驶舱画面（双表流光布局）

/// 投屏画布上的驾驶舱：左右双环形表（左 GPS 速度 / 右电量）+ 底部电压电流行。
/// 设计基准 1024×480（极核 6.2 寸）；其他尺寸由转码器 fittedBuffer 等比缩放。
/// 数据由调用方注入（CockpitRenderer 每帧构造），视图保持无状态便于 ImageRenderer 直出。
struct CockpitCanvas: View {
    var speed: Double
    var soc: Double
    var power: Double
    var voltage: Double
    var current: Double
    var telemetryConnected: Bool
    var flowLabel: String
    var gpsFresh: Bool

    private func ring(_ title: String, value: Double, main: String, unit: String,
                      sub: String, accent: Color, dim: Color) -> some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .tracking(3)
            ZStack {
                // 底环（270° 弧，缺口朝下）
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(dim, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(135))
                // 数值环
                Circle()
                    .trim(from: 0, to: 0.75 * min(max(value, 0), 1))
                    .stroke(
                        AngularGradient(colors: [accent.opacity(0.35), accent],
                                        center: .center, startAngle: .degrees(135),
                                        endAngle: .degrees(405)),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .shadow(color: accent.opacity(0.6), radius: 8)
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(main)
                            .font(.system(size: 64, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(unit)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
            }
            .frame(width: 168, height: 168)
            Text(sub)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.015, green: 0.03, blue: 0.05),
                         Color(red: 0.04, green: 0.07, blue: 0.12)],
                startPoint: .top, endPoint: .bottom)
            VStack(spacing: 10) {
                // 顶栏：标题 + 数据流向
                HStack {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(gpsFresh ? Color(hex: 0x38BDF8) : Color.white.opacity(0.25))
                            .frame(width: 8, height: 8)
                        Text("驾驶舱 · GPS 车速")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    Spacer()
                    Text(telemetryConnected ? flowLabel : "未连接电池数据")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(telemetryConnected
                                         ? Color(hex: 0x38BDF8).opacity(0.9)
                                         : .white.opacity(0.4))
                }
                .padding(.horizontal, 34)
                .padding(.top, 14)

                Spacer(minLength: 0)

                HStack(spacing: 30) {
                    ring("SPEED",
                         value: speed / 140,
                         main: "\(Int(speed.rounded()))",
                         unit: "km/h",
                         sub: gpsFresh ? "GPS 定位中" : "等待 GPS 信号",
                         accent: Color(hex: 0x38BDF8),
                         dim: Color.white.opacity(0.10))
                    ring("BATTERY",
                         value: telemetryConnected ? soc / 100 : 0,
                         main: telemetryConnected ? "\(Int(soc.rounded()))" : "--",
                         unit: "%",
                         sub: telemetryConnected
                             ? String(format: "%.1fV · %.0fW", voltage, abs(power))
                             : "连接保护板 / 计量模块",
                         accent: telemetryConnected
                             ? (soc <= 20 ? Color(hex: 0xEF4444)
                                : (soc <= 45 ? Color(hex: 0xF59E0B) : Color(hex: 0x22C55E)))
                             : Color.white.opacity(0.3),
                         dim: Color.white.opacity(0.10))
                }
                .padding(.horizontal, 20)

                Spacer(minLength: 0)

                // 底栏：电压 / 电流
                HStack(spacing: 26) {
                    Text(telemetryConnected ? String(format: "总压 %.1f V", voltage) : "总压 -- V")
                    Text(telemetryConnected ? String(format: "电流 %.1f A", abs(current)) : "电流 -- A")
                    Text(String(format: "功率 %.0f W", abs(power)))
                }
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.55))
                .padding(.bottom, 18)
            }
        }
    }
}

// MARK: - 驾驶舱渲染循环

/// 把驾驶舱 SwiftUI 画面按 ~15fps 渲成像素帧喂给转码器。
/// 转码器只认「最新帧」槽位，驾驶舱与 CarPlay 解码帧互斥使用（videoSource 切换），
/// 之后的编码/仪表送帧/画中画/网页预览链路完全复用，无需感知画面来源。
/// 类不加 @MainActor（控制器非隔离方法要同步 start/stop）；
/// 渲染本体 renderOnce 走 MainActor（ImageRenderer 要求）。
final class CockpitRenderer {
    static let shared = CockpitRenderer()

    /// 渲染画布尺寸（对齐极核 6.2 寸默认输出）
    private static let canvasWidth = 1024
    private static let canvasHeight = 480
    /// 渲染帧率：仪表读数变化本身就在 1–3Hz，15fps 足够顺滑且 CPU 可控
    private static let interval: TimeInterval = 1.0 / 15.0

    private var timer: Timer?
    private var transcoderRef: CPVideoTranscoder?
    private var pixelBuffer: CVPixelBuffer?
    /// 与 BMSOverlayBurnIn 同款的合成上下文：CGImage → CIImage → 像素缓冲，
    /// 方向由 CI 统一处理（叠画烧录已长期验证），不手写 CGContext 翻转
    private lazy var compositor = CIContext(options: [.cacheIntermediates: false])

    func start(transcoder: CPVideoTranscoder) {
        guard timer == nil else { return }
        transcoderRef = transcoder
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.renderOnce() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // 首帧立即出，不等第一个 tick
        Task { @MainActor [weak self] in self?.renderOnce() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        transcoderRef = nil
        pixelBuffer = nil
    }

    @MainActor
    private func renderOnce() {
        guard let transcoder = transcoderRef else { return }
        let telemetry = BMSOverlayBurnIn.shared
        let location = CockpitLocationSource.shared
        let view = CockpitCanvas(
            speed: location.speedKmh,
            soc: Double(telemetry.previewRealtime?.soc ?? 0),
            power: Double(telemetry.previewRealtime?.power ?? 0),
            voltage: telemetry.previewRealtime?.totalVoltage ?? 0,
            current: telemetry.previewRealtime?.current ?? 0,
            telemetryConnected: telemetry.previewConnected,
            flowLabel: telemetry.previewRealtime?.flowLabel ?? "—",
            gpsFresh: location.gpsActive
        )
        .frame(width: CGFloat(Self.canvasWidth), height: CGFloat(Self.canvasHeight))
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let cg = renderer.cgImage else { return }
        guard let buffer = Self.pixelBuffer(width: Self.canvasWidth,
                                            height: Self.canvasHeight,
                                            slot: &pixelBuffer) else { return }
        let ci = CIImage(cgImage: cg)
        compositor.render(ci, to: buffer,
                          bounds: CGRect(x: 0, y: 0,
                                         width: Self.canvasWidth, height: Self.canvasHeight),
                          colorSpace: CGColorSpaceCreateDeviceRGB())
        transcoder.append(pixelBuffer: buffer)
    }

    /// 复用的 BGRA 像素缓冲（逐帧复用同一块 IOSurface，零分配 churn）
    private static func pixelBuffer(width: Int, height: Int,
                                    slot: inout CVPixelBuffer?) -> CVPixelBuffer? {
        if let existing = slot,
           CVPixelBufferGetWidth(existing) == width,
           CVPixelBufferGetHeight(existing) == height {
            return existing
        }
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height,
            kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary,
            &buffer)
        guard status == kCVReturnSuccess, let buffer else { return nil }
        slot = buffer
        return buffer
    }
}
