import SwiftUI
import UIKit
import CoreImage

/// 预览 / 全屏上的 BMS 叠画卡片（玻璃 HUD）。
///
/// 2026-12-01 重做：所有字号/间距都按卡片实际宽度等比推导（cardWidth 驱动），
/// 预览层与烧录渲染共用同一套比例 —— 预览里多大，投到仪表上就多大（所见即所得），
/// 修复旧版「预览用固定字号、烧录用固定逻辑宽」导致的两边比例对不上的问题。
struct BMSOverlayCard: View {
    let realtime: BMSRealtime?
    let connected: Bool
    /// 卡片逻辑宽度：字号/间距全部按它等比推导（预览 = 画布宽×占比；烧录 = 渲染基准宽）
    let cardWidth: CGFloat
    /// 显示字段开关（由配置驱动）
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
    /// 电量条颜色：电池语义（<20% 红、<45% 橙、其余绿），与充放状态色解耦
    private var socBarColor: Color {
        let soc = connected ? (realtime?.soc ?? 0) : 0
        if soc <= 20 { return Color(hex: 0xEF4444) }
        if soc <= 45 { return Color(hex: 0xF59E0B) }
        return Color(hex: 0x22C55E)
    }

    // MARK: 等比字号（相对卡片宽度）

    private var flowSize: CGFloat { cardWidth * 0.085 }
    private var valueSize: CGFloat { cardWidth * 0.175 }
    private var unitSize: CGFloat { cardWidth * 0.095 }
    private var metricSize: CGFloat { cardWidth * 0.082 }
    private var hPadding: CGFloat { cardWidth * 0.075 }
    private var vPadding: CGFloat { cardWidth * 0.062 }
    private var barHeight: CGFloat { max(3, cardWidth * 0.02) }

    var body: some View {
        VStack(alignment: .center, spacing: cardWidth * 0.045) {
            // 状态行：状态灯 + 充/放/均衡标签，一眼读出当前流向
            HStack(spacing: cardWidth * 0.035) {
                Circle()
                    .fill(accent)
                    .frame(width: flowSize * 0.55, height: flowSize * 0.55)
                    .shadow(color: accent.opacity(0.8), radius: flowSize * 0.35)
                Text(connected ? flow : "未连接")
                    .font(.system(size: flowSize, weight: .bold, design: .rounded))
                    .foregroundStyle(connected ? Color.white.opacity(0.9) : Color.white.opacity(0.45))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            // 主视觉：SOC 大数字
            HStack(alignment: .firstTextBaseline, spacing: cardWidth * 0.015) {
                Text(connected ? "\(realtime?.soc ?? 0)" : "--")
                    .font(.system(size: valueSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text("%")
                    .font(.system(size: unitSize, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
            }

            // SOC 电量条：渐变随电量变色，隔一米也能读出余量
            Capsule()
                .fill(Color.white.opacity(0.14))
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule()
                            .fill(LinearGradient(
                                colors: [socBarColor.opacity(0.95), socBarColor.opacity(0.55)],
                                startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(0, geo.size.width * min(max(Double(connected ? (realtime?.soc ?? 0) : 0), 0), 100) / 100))
                            .animation(.easeOut(duration: 0.3), value: connected ? (realtime?.soc ?? 0) : 0)
                    }
                }
                .frame(height: barHeight)
                .padding(.horizontal, hPadding * 0.35)

            if metricsLineVisible {
                Text(metricsLine)
                    .font(.system(size: metricSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            if footerVisible {
                Text(footerLine)
                    .font(.system(size: metricSize * 0.88, weight: .medium))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .padding(.horizontal, hPadding)
        .padding(.vertical, vPadding)
        .background {
            let radius: CGFloat = compactChrome ? 12 : 14
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                // 投屏烧录用实色渐变（ImageRenderer 对 material 常渲成灰块），透明度可调少遮挡；
                // 预览路径保留 ultraThinMaterial 玻璃观感
                .fill(compactChrome
                      ? AnyShapeStyle(LinearGradient(
                          colors: [Color(red: 0.05, green: 0.09, blue: 0.14).opacity(backgroundOpacity),
                                   Color(red: 0.02, green: 0.04, blue: 0.08).opacity(backgroundOpacity * 0.82)],
                          startPoint: .top, endPoint: .bottom))
                      : AnyShapeStyle(.ultraThinMaterial.opacity(0.72)))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                )
                .overlay(alignment: .top) {
                    // 顶部状态色细线：充/放/均衡一眼可辨，也让卡片不再死板
                    LinearGradient(
                        colors: [accent.opacity(0), accent.opacity(0.6), accent.opacity(0)],
                        startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1.4)
                        .padding(.horizontal, 16)
                }
                .shadow(color: accent.opacity(compactChrome ? 0.20 : 0.25),
                        radius: compactChrome ? 6 : 9, y: 2)
        }
    }

    /// 中排指标（总压/电流/功率/压差，按显示字段开关拼接）
    private var metricsLineVisible: Bool {
        fields.contains(.voltage) || fields.contains(.current) || fields.contains(.power) || fields.contains(.diff)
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
        /// 手动拖拽位置（画布比例，卡片中心）；nil 用四角预设
        var point: CGPoint?
    }

    /// 烧录渲染基准宽：按这个逻辑宽度出图（scale 2 × 300 = 600px 源），
    /// 合成时再缩到画布宽×占比的目标宽。字号随 cardWidth 等比推导，
    /// 缩到目标宽后的相对字号与预览层完全一致（所见即所得）。
    private static let renderBaseWidth: CGFloat = 300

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
        let point = BMSOverlayConfig.customPoint
        let key = "\(connected)|\(soc)|\(voltage)|\(current)|\(power)|\(flow)|\(size.rawValue)|\(fields.map(\.rawValue).sorted().joined())|\(position.rawValue)|\(opacity)|\(point.map { "\($0.x),\($0.y)" } ?? "-")"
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
            cardWidth: Self.renderBaseWidth,
            compactChrome: true,
            backgroundOpacity: opacity
        )
        .frame(width: Self.renderBaseWidth)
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
            // 贴边距离 5%：卡片不顶画面边框
            marginRatio: 0.05,
            point: point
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

        // 手动拖拽位置：卡片中心对齐用户放置的比例点（夹在画布内）
        if let center = snap.point {
            let halfW = targetW / 2
            let halfH = targetH / 2
            let cx = min(max(center.x * canvasWidth, halfW + 4), canvasWidth - halfW - 4)
            let cy = min(max(center.y * canvasHeight, halfH + 4), canvasHeight - halfH - 4)
            let placed = overlay
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .transformed(by: CGAffineTransform(translationX: cx - halfW, y: cy - halfH))
            return placed.composited(over: base)
        }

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

// MARK: - 可拖拽预览叠画（手动放置位置）

/// 预览层叠画：位置 = 画布比例点（卡片中心），拖动实时跟手、松手持久化。
/// 烧录合成按同一比例点放置（见 BMSOverlayBurnIn.composite 的 point 分支）。
struct BMSDraggableOverlay: View {
    let size: BMSOverlayConfig.Size
    let fields: Set<BMSOverlayConfig.Field>
    let realtime: BMSRealtime?
    let connected: Bool
    let canvas: CGSize
    /// 设置页 mock 预览用：实色底（ImageRenderer 不支持 material）
    var compactChrome: Bool = false
    var backgroundOpacity: Double = BMSOverlayConfig.overlayOpacity
    /// 松手写入自定义位置后回调（设置页据此把四角预设切成「自定义」态）
    var onCustomPlace: (() -> Void)? = nil

    @State private var dragOffset: CGSize = .zero
    @State private var dragging = false

    var body: some View {
        // 拆分子表达式：嵌套 min/max 会把类型检查拖爆（compiler unable to type-check）
        let center = BMSOverlayConfig.overlayCenter(in: canvas)
        let cardWidth = canvas.width * size.widthRatio
        let halfW = cardWidth / 2
        let rawX = center.x * canvas.width + dragOffset.width
        let rawY = center.y * canvas.height + dragOffset.height
        let x = min(max(rawX, halfW), canvas.width - halfW)
        // 纵向徽章估高（含 padding，保守取宽的 0.72），避免拖拽时卡片越出黑框
        let halfH = (cardWidth * 0.72) / 2
        let y = min(max(rawY, halfH), canvas.height - halfH)
        return BMSOverlayCard(
            realtime: realtime,
            connected: connected,
            cardWidth: cardWidth,
            fields: fields,
            compactChrome: compactChrome,
            backgroundOpacity: backgroundOpacity
        )
        .frame(width: cardWidth)
        .scaleEffect(dragging ? 1.04 : 1)
        .opacity(dragging ? 0.92 : 1)
        .position(x: x, y: y)
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: dragging)
        // highPriorityGesture：设置弹窗里 mock 预览嵌在 ScrollView 内，
        // 普通 gesture 会被滚动手势抢走（拖两下页面先滚），高优先级保证卡片拖拽优先。
        .highPriorityGesture(
            DragGesture()
                .onChanged { value in
                    dragging = true
                    dragOffset = value.translation
                }
                .onEnded { value in
                    let nx = min(max((center.x * canvas.width + value.translation.width) / canvas.width, 0.05), 0.95)
                    let ny = min(max((center.y * canvas.height + value.translation.height) / canvas.height, 0.05), 0.95)
                    BMSOverlayConfig.customPoint = CGPoint(x: nx, y: ny)
                    dragOffset = .zero
                    dragging = false
                    onCustomPlace?()
                }
        )
    }
}
