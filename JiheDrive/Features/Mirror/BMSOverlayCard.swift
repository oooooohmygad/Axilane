import SwiftUI
import UIKit
import CoreImage

/// 预览 / 全屏上的 BMS 叠画卡片：紧凑 HUD，电量不再抢视觉。
struct BMSOverlayCard: View {
    let realtime: BMSRealtime?
    let connected: Bool
    var size: BMSOverlayConfig.Size = BMSOverlayConfig.size
    var fields: Set<BMSOverlayConfig.Field> = BMSOverlayConfig.fields
    /// 设置页缩略预览时略收紧阴影
    var compactChrome: Bool = false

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

    private var socValue: Int { connected ? (realtime?.soc ?? 0) : 0 }
    private var corner: CGFloat { compactChrome ? 12 : 14 }

    var body: some View {
        VStack(alignment: .leading, spacing: size == .compact ? 7 : 8) {
            statusRow
            if fields.contains(.soc) {
                socBar
            }
            if showsMetrics {
                metricsGrid
            }
            if fields.contains(.cells) || fields.contains(.temperature) {
                footerRow
            }
        }
        .padding(size.padding)
        .background {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(compactChrome
                      ? AnyShapeStyle(Color(red: 0.06, green: 0.09, blue: 0.14).opacity(0.92))
                      : AnyShapeStyle(.ultraThinMaterial))
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.22), accent.opacity(0.28), Color.white.opacity(0.06)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(compactChrome ? 0.18 : 0.28), radius: compactChrome ? 6 : 10, y: 3)
        }
    }

    /// 状态左、电量右，电量克制不抢戏
    private var statusRow: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(connected ? accent : Color.white.opacity(0.35))
                    .frame(width: 6, height: 6)
                Text(connected ? flow : "未连接")
                    .font(.system(size: size.metricSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(connected ? accent : .white.opacity(0.45))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.08)))

            Spacer(minLength: 4)

            if fields.contains(.soc) {
                HStack(alignment: .lastTextBaseline, spacing: 1) {
                    Text(connected ? "\(socValue)" : "--")
                        .font(.system(size: size.valueSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("%")
                        .font(.system(size: size.metricSize, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }

    private var socBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.75), accent],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: geo.size.width * CGFloat(min(max(Double(socValue) / 100, 0), 1)))
            }
        }
        .frame(height: size == .compact ? 3 : 4)
    }

    private var showsMetrics: Bool {
        fields.contains(.voltage) || fields.contains(.current) || fields.contains(.power)
    }

    /// 仪表格：电压 | 电流 并排小格，功率通栏居中
    private var metricsGrid: some View {
        let gap: CGFloat = size == .compact ? 5 : 6
        return VStack(spacing: gap) {
            if fields.contains(.voltage) || fields.contains(.current) {
                HStack(spacing: gap) {
                    if fields.contains(.voltage) {
                        metricTile(
                            label: "电压",
                            value: connected ? String(format: "%.1f", realtime?.totalVoltage ?? 0) : "--",
                            unit: "V"
                        )
                    }
                    if fields.contains(.current) {
                        metricTile(
                            label: "电流",
                            value: connected ? String(format: "%.1f", abs(realtime?.current ?? 0)) : "--",
                            unit: "A"
                        )
                    }
                }
            }
            if fields.contains(.power) {
                metricTile(
                    label: "功率",
                    value: connected ? "\(abs(realtime?.power ?? 0))" : "--",
                    unit: "W",
                    emphasize: true
                )
            }
        }
    }

    private func metricTile(label: String, value: String, unit: String, emphasize: Bool = false) -> some View {
        VStack(alignment: emphasize ? .center : .leading, spacing: 2) {
            Text(label)
                .font(.system(size: max(9, size.metricSize - 2), weight: .medium))
                .foregroundStyle(.white.opacity(0.42))
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: emphasize ? size.valueSize : size.metricSize + 2, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(unit)
                    .font(.system(size: max(9, size.metricSize - 1), weight: .semibold))
                    .foregroundStyle(accent.opacity(0.9))
            }
        }
        .frame(maxWidth: .infinity, alignment: emphasize ? .center : .leading)
        .padding(.horizontal, size == .compact ? 8 : 10)
        .padding(.vertical, size == .compact ? 6 : 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(emphasize ? 0.10 : 0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
                )
        )
    }

    private var footerRow: some View {
        HStack(spacing: 8) {
            if fields.contains(.cells) {
                let count = realtime?.cellCount ?? 0
                let diff = realtime?.voltageDiff ?? 0
                Text(connected
                      ? (count > 0 ? "\(count)串 · 压差 \(String(format: "%.0f", diff * 1000)) mV" : "无单体")
                      : "单体 —")
                    .font(.system(size: max(9, size.metricSize - 1), weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
            if fields.contains(.temperature) {
                let temps = realtime?.temperatures ?? []
                let mos = realtime?.mosTemperature ?? 0
                let shown: String = {
                    if !temps.isEmpty { return "\(temps.max() ?? 0)°" }
                    if mos != 0 { return "\(mos)°" }
                    return "--°"
                }()
                Label(connected ? shown : "--°", systemImage: "thermometer.medium")
                    .font(.system(size: max(9, size.metricSize - 1), weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .labelStyle(.titleAndIcon)
            }
        }
    }
}

// MARK: - 投屏烧录（JPEG / 极核 / 画中画）

/// 把叠画卡片渲成位图，供转码器合成进输出帧。
final class BMSOverlayBurnIn: @unchecked Sendable {
    static let shared = BMSOverlayBurnIn()

    private var cachedKey = ""
    private var lastRender: TimeInterval = 0
    private let lock = NSLock()
    private var lockedSnapshot: Snapshot?

    struct Snapshot: @unchecked Sendable {
        let image: CGImage
        let position: BMSOverlayConfig.Position
        let widthRatio: CGFloat
        let marginRatio: CGFloat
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
        let key = "\(connected)|\(soc)|\(voltage)|\(current)|\(power)|\(flow)|\(size.rawValue)|\(fields.map(\.rawValue).sorted().joined())|\(position.rawValue)"
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let hasCache = lockedSnapshot != nil
        lock.unlock()
        // 数据变了立刻重渲；相同内容最多 0.35s 一拍，避免拖慢投屏
        if key == cachedKey, hasCache, now - lastRender < 0.35 {
            return
        }

        let card = BMSOverlayCard(
            realtime: realtime,
            connected: connected,
            size: size,
            fields: fields,
            compactChrome: true
        )
        .frame(width: size.renderWidth)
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
            marginRatio: 0.022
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
