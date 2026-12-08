import SwiftUI

/// Preserve the reviewed phone device card artwork and Bento treatment.
struct AxilaneDeviceCardIcon: View {
    let kind: DeviceKind

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: BentoTokens.controlRadius, style: .continuous)
                .fill(bentoDeviceAccent(kind).fill)
            if kind == .dashcam {
                dashcamGlyph(color: BentoTokens.coloredInk)
            } else {
                Image(systemName: kind.icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(BentoTokens.coloredInk)
            }
        }
        .frame(width: 46, height: 46)
    }

    // Phone icon treatment only; keep original DeviceKind classification and scanning logic.
    private func bentoDeviceAccent(_ kind: DeviceKind) -> BentoAccent {
        switch kind {
        case .bms: return .lime
        case .shilanLight: return .sky
        case .charger: return .amber
        case .dianjingMeter: return .lavender
        case .lamp: return .amber
        case .dashcam: return .pink
        case .meterZX, .meterBlueBabe, .meterDL: return .sage
        }
    }

    /// 行车记录仪定制图标：机身 + 镜头 + 顶部支架（替代通用摄像机符号）
    private func dashcamGlyph(color: Color) -> some View {
        ZStack {
            // 顶部支架：横条 + 连接颈
            Rectangle().fill(color).frame(width: 12, height: 2.5).offset(y: -11)
            Rectangle().fill(color).frame(width: 3, height: 4).offset(y: -8.2)
            // 机身
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(color)
                .frame(width: 26, height: 15)
            // 镜头（镂空感：白圈 + 色芯）
            Circle().fill(Color.white.opacity(0.92)).frame(width: 9.5, height: 9.5)
            Circle().fill(color).frame(width: 4.5, height: 4.5)
        }
        .frame(width: 24, height: 24)
    }
}
