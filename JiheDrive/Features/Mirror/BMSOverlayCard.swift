import SwiftUI
import UIKit
import CoreImage

/// 预览 / 全屏上的 BMS 叠画卡片（玻璃 HUD，比参考 App 的纯文字条更清晰）。
struct BMSOverlayCard: View {
    let realtime: BMSRealtime?
    let connected: Bool
    var size: BMSOverlayConfig.Size = BMSOverlayConfig.size
    var fields: Set<BMSOverlayConfig.Field> = BMSOverlayConfig.fields
    /// 设置页缩略预览时略收紧阴影
    var compactChrome: Bool = false
    /// 卡片背景透明度（烧录路径从配置读；预览保持默认 0.55 观感）
    var backgroundOpacity: Double = BMSOverlayConfig.overlayOpacity

    private var flow: String { realtime?.flowLabel ?? "—" }
    private var accent: Color {
        guard connected, let realtime else { return Theme.secondary }
        switch realtime.flowLabel {
        case "充电中": return Theme.green
        case "放电中": return Color(hex: 0x38BDF8)
        case "均衡中": return Theme.orange
        default: return Theme.brand
        }
    }

    var body: some View {
        // 2026-11-30 重设计：居中玻璃药丸（更窄、内容居中、不再顶着画面边）
        // 第一行：大字电量；第二行：指标单行（总压/电流/功率/压差）；第三行：串数/温度
        VStack(alignment: .center, spacing: size == .compact ? 3 : 5) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: size.titleSize, weight: .bold))
                    .foregroundStyle(accent)
                if fields.contains(.soc) {
                    Text(connected ? "\(realtime?.soc ?? 0)" : "--")
                        .font(.system(size: size.valueSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("%")
                        .font(.system(size: size.metricSize, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }

            if metricsLineVisible {
                Text(metricsLine)
                    .font(.system(size: size.metricSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if footerVisible {
                Text(footerLine)
                    .font(.system(size: size.metricSize - 1, weight: .medium))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        // 固定宽度卡片内内容整体居中：不再出现「内容靠左、右侧空一大截」
        .frame(maxWidth: .infinity)
        .padding(.horizontal, size.padding)
        .padding(.vertical, max(6, size.padding - 4))
        .background {
            RoundedRectangle(cornerRadius: compactChrome ? 10 : 14, style: .continuous)
                // 投屏烧录用实色（ImageRenderer 对 material 常渲成灰块），透明度可调少遮挡
                .fill(compactChrome
                      ? AnyShapeStyle(Color(red: 0.05, green: 0.08, blue: 0.12).opacity(backgroundOpacity))
                      : AnyShapeStyle(.ultraThinMaterial.opacity(0.72)))
                .overlay(
                    RoundedRectangle(cornerRadius: compactChrome ? 10 : 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(compactChrome ? 0.14 : 0.25), radius: compactChrome ? 5 : 9, y: 2)
        }
    }

    /// 中排指标（总压/电流/功率/压差，按显示字段开关拼接）
    private var metricsLineVisible: Bool {
        fields.contains(.voltage) || fields.contains(.current)
            || fields.contains(.power) || fields.contains(.diff)
    }

    private var metricsLine: String {
        var parts: [String] = []
        if fields.contains(.voltage) {
            parts.append(connected ? String(format: "%.1fV", realtime?.totalVoltage ?? 0) : "--V")
        }
        if fields.contains(.current) {
            parts.append(connected ? String(format: "%.1fA", abs(realtime?.current ?? 0)) : "--A")
        }
        if fields.contains(.power) {
            parts.append(connected ? "\(abs(realtime?.power ?? 0))W" : "--W")
        }
        if fields.contains(.diff) {
            let mv = Int((realtime?.voltageDiff ?? 0) * 1000)
            parts.append(connected ? "Δ\(mv)mV" : "--mV")
        }
        return parts.joined(separator: " · ")
    }

    private var footerVisible: Bool {
        (fields.contains(.cells) || fields.contains(.temperature)) && connected
    }

    private var footerLine: String {
        var parts: [String] = []
        if fields.contains(.cells) {
            let count = realtime?.cellCount ?? 0
            parts.append(count > 0 ? "\(count)串" : "无单体")
        }
        if fields.contains(.temperature) {
            let temps = realtime?.temperatures ?? []
            let mos = realtime?.mosTemperature ?? 0
            let shown = !temps.isEmpty ? "\(temps.max() ?? 0)°" : (mos != 0 ? "\(mos)°" : "--°")
            parts.append(shown)
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 投屏烧录（JPEG / 极核 / 画中画）

/// 把叠画卡片渲成位图，供转码器合成进输出帧。
/// 自带 1s 定时刷新（直读 BMSStore / 配置），不依赖任何页面的 SwiftUI onChange——
/// 之前挂在 MirrorView onChange 上，投屏时切页/锁屏就停刷，仪表上的数据随之冻结。
final class BMSOverlayBurnIn: ObservableObject, @unchecked Sendable {
    static let shared = BMSOverlayBurnIn()

    /// 画面上预览用的数据源（保护板优先，未连保护板时退到计量模块），1Hz 去重后发布。
    /// MirrorView 只观察这一处：直接观察 BMSStore 会被每条 BLE 通知触发的整页重算拖死主线程。
    @Published private(set) var previewRealtime: BMSRealtime?
    @Published private(set) var previewConnected = false
    private var previewKey = ""

    private var cachedKey = ""
    private var lastRender: TimeInterval = 0
    private let lock = NSLock()
    private var lockedSnapshot: Snapshot?
    private var lockedGlow: GlowSnapshot?
    /// App 是否在后台（MirrorView 随 scenePhase 写入）。
    /// 后台时 SwiftUI 全树重算 + 系统快照都在抢主线程，渲染节流拉长到 3s 防卡顿。
    private static let bgLock = NSLock()
    private static var bgFlag = false
    static var isAppBackground: Bool {
        get { bgLock.withLock { bgFlag } }
        set { bgLock.withLock { bgFlag = newValue } }
    }

    struct Snapshot: @unchecked Sendable {
        let image: CGImage
        let position: BMSOverlayConfig.Position
        let widthRatio: CGFloat
        let marginRatio: CGFloat
        /// 氛围光联动色（glowMode 非 off 且 BMS 在线时才有；nil = 用画面原色）
        let glowRGB: (r: Double, g: Double, b: Double)?
    }

    /// 氛围光独立快照：与叠画卡片开关解耦——卡片关掉后氛围光照常烧进投屏画面
    struct GlowSnapshot: @unchecked Sendable {
        let rgb: (r: Double, g: Double, b: Double)
    }

    init() {
        startAutoRefresh()
    }

    /// 主线程 1s 一拍：数据源直接读 BMSStore.shared（投屏保活下持续轮询），
    /// 渲染仍受 0.8s 节流 + key 去重，静止时零开销
    private func startAutoRefresh() {
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.autoRefresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    @MainActor
    private func autoRefresh() {
        let active = currentOverlaySource()
        publishPreview(active.realtime, connected: active.connected)
        refresh(
            realtime: active.realtime,
            connected: active.connected,
            enabled: BMSOverlayConfig.enabled,
            position: BMSOverlayConfig.position,
            size: BMSOverlayConfig.size,
            fields: BMSOverlayConfig.fields
        )
    }

    /// 预览数据只在「看得见的字段」变化时才发布，静止时零刷新
    @MainActor
    private func publishPreview(_ realtime: BMSRealtime?, connected: Bool) {
        let key = "\(connected)|\(realtime?.soc ?? -1)|\(Int((realtime?.totalVoltage ?? 0) * 10))"
            + "|\(Int((realtime?.current ?? 0) * 10))|\(realtime?.power ?? 0)|\(realtime?.flowLabel ?? "-")"
            + "|\(realtime?.cellCount ?? 0)"
        guard key != previewKey else { return }
        previewKey = key
        previewRealtime = realtime
        previewConnected = connected
    }

    /// 叠画数据源：保护板优先；没连保护板时退到计量模块（zx / 蓝宝），
    /// 这样只带计量模块也能在投屏画面上看到电量与电流。
    /// 计量快照超过 8 秒没更新视为掉线，不再显示过期读数。
    @MainActor
    private func currentOverlaySource() -> (realtime: BMSRealtime?, connected: Bool) {
        let ble = DeviceBLEManager.shared
        if ble.isConnected(.bms), let rt = BMSStore.shared.realtime {
            return (rt, true)
        }
        if ble.isConnected(.meterZX), let snap = ZxMeterStore.shared.meterSnapshot, !snap.isStale {
            return (snap.asRealtime, true)
        }
        if ble.isConnected(.meterBlueBabe), let snap = BlueBabeMeterStore.shared.snapshot, !snap.isStale {
            return (snap.asRealtime, true)
        }
        return (nil, false)
    }

    @MainActor
    func refresh(
        realtime: BMSRealtime?,
        connected: Bool,
        enabled: Bool = BMSOverlayConfig.enabled,
        position: BMSOverlayConfig.Position = BMSOverlayConfig.position,
        size: BMSOverlayConfig.Size = BMSOverlayConfig.size,
        fields: Set<BMSOverlayConfig.Field> = BMSOverlayConfig.fields
    ) {
        // 氛围光独立于叠画卡片开关：先无条件刷新光色（1s 一拍，开销可忽略），
        // 卡片关掉时氛围光照常烧进投屏画面
        let glow = BMSOverlayConfig.glowRGB(for: realtime, connected: connected)
        lock.lock()
        lockedGlow = glow.map { GlowSnapshot(rgb: $0) }
        lock.unlock()

        guard enabled else {
            cachedKey = ""
            lock.lock()
            lockedSnapshot = nil
            lock.unlock()
            return
        }

        let soc = realtime?.soc ?? -1
        let voltage = Int((realtime?.totalVoltage ?? 0) * 10)
        let current = Int((realtime?.current ?? 0) * 10)
        let power = realtime?.power ?? 0
        let flow = realtime?.flowLabel ?? "-"
        let opacity = BMSOverlayConfig.overlayOpacity
        let key = "\(connected)|\(soc)|\(voltage)|\(current)|\(power)|\(flow)|\(size.rawValue)|\(fields.map(\.rawValue).sorted().joined())|\(position.rawValue)|\(opacity)"
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let hasCache = lockedSnapshot != nil
        lock.unlock()
        let throttle = Self.isAppBackground ? 3.0 : 0.8
        if key == cachedKey, hasCache, now - lastRender < throttle {
            return
        }

        let card = BMSOverlayCard(
            realtime: realtime,
            connected: connected,
            size: size,
            fields: fields,
            compactChrome: true,
            backgroundOpacity: opacity
        )
        .frame(width: size == .compact ? 168 : (size == .regular ? 210 : 260))
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let cg = renderer.cgImage else { return }
        cachedKey = key
        lastRender = now
        let snap = Snapshot(
            image: cg,
            position: position,
            widthRatio: size.widthRatio,
            // 贴边距离从 2.8% 加大到 5%：卡片不再顶着画面边框
            marginRatio: 0.05,
            glowRGB: glow
        )
        lock.lock()
        lockedSnapshot = snap
        lock.unlock()
    }

    /// 转码线程安全读取。
    func currentSnapshot() -> Snapshot? {
        lock.lock()
        defer { lock.unlock() }
        return lockedSnapshot
    }

    /// 氛围光快照（转码线程安全读取；与叠画卡片开关无关）。
    func currentGlow() -> GlowSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return lockedGlow
    }
}

extension BMSOverlayBurnIn {
    /// 在画布坐标系合成叠画（原点左下，CI 惯例）。可在任意线程调用。
    nonisolated static func composite(
        base: CIImage,
        canvasWidth: CGFloat,
        canvasHeight: CGFloat,
        snapshot: Snapshot?
    ) -> CIImage {
        guard let snap = snapshot else { return base }
        let overlay = CIImage(cgImage: snap.image)
        let targetW = canvasWidth * snap.widthRatio
        let scale = targetW / max(overlay.extent.width, 1)
        let targetH = overlay.extent.height * scale
        let marginX = canvasWidth * snap.marginRatio
        let marginY = canvasHeight * snap.marginRatio
        let x: CGFloat
        let y: CGFloat
        switch snap.position {
        case .topLeading:
            x = marginX
            y = canvasHeight - marginY - targetH
        case .topTrailing:
            x = canvasWidth - marginX - targetW
            y = canvasHeight - marginY - targetH
        case .bottomLeading:
            x = marginX
            y = marginY
        case .bottomTrailing:
            x = canvasWidth - marginX - targetW
            y = marginY
        }
        let placed = overlay
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: x, y: y))
        return placed.composited(over: base)
    }
}
