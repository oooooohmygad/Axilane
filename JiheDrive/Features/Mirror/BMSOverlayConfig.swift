import Foundation
import SwiftUI

/// CarPlay 预览 / 投屏 BMS 叠画配置：开关 · 四角位置 · 尺寸 · 字段。
enum BMSOverlayConfig {

    enum Position: String, CaseIterable, Identifiable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        var id: String { rawValue }
        var title: String {
            switch self {
            case .topLeading: return "左上"
            case .topTrailing: return "右上"
            case .bottomLeading: return "左下"
            case .bottomTrailing: return "右下"
            }
        }
        var alignment: Alignment {
            switch self {
            case .topLeading: return .topLeading
            case .topTrailing: return .topTrailing
            case .bottomLeading: return .bottomLeading
            case .bottomTrailing: return .bottomTrailing
            }
        }
        /// scaleEffect 锚点用（UnitPoint，Alignment 不能直接转）
        var unitPoint: UnitPoint {
            switch self {
            case .topLeading: return .topLeading
            case .topTrailing: return .topTrailing
            case .bottomLeading: return .bottomLeading
            case .bottomTrailing: return .bottomTrailing
            }
        }
        var icon: String {
            switch self {
            case .topLeading: return "arrow.up.left"
            case .topTrailing: return "arrow.up.right"
            case .bottomLeading: return "arrow.down.left"
            case .bottomTrailing: return "arrow.down.right"
            }
        }
    }

    enum Size: String, CaseIterable, Identifiable {
        case compact, regular, large

        var id: String { rawValue }
        var title: String {
            switch self {
            case .compact: return "紧凑"
            case .regular: return "标准"
            case .large: return "放大"
            }
        }
        /// 叠画卡片相对预览宽度的比例（给双格指标留宽，仍避免电量巨字）
        var widthRatio: CGFloat {
            switch self {
            case .compact: return 0.28
            case .regular: return 0.34
            case .large: return 0.42
            }
        }
        /// ImageRenderer 逻辑宽度
        var renderWidth: CGFloat {
            switch self {
            case .compact: return 168
            case .regular: return 200
            case .large: return 236
            }
        }
        var padding: CGFloat {
            switch self {
            case .compact: return 8
            case .regular: return 10
            case .large: return 12
            }
        }
        var titleSize: CGFloat {
            switch self {
            case .compact: return 10
            case .regular: return 11
            case .large: return 12
            }
        }
        /// 电量数字：刻意小于旧版，和状态/指标同视觉层级
        var valueSize: CGFloat {
            switch self {
            case .compact: return 15
            case .regular: return 17
            case .large: return 19
            }
        }
        var metricSize: CGFloat {
            switch self {
            case .compact: return 10
            case .regular: return 11
            case .large: return 12
            }
        }
    }

    enum Field: String, CaseIterable, Identifiable {
        case soc, voltage, current, power, cells, temperature

        var id: String { rawValue }
        var title: String {
            switch self {
            case .soc: return "电量"
            case .voltage: return "总压"
            case .current: return "电流"
            case .power: return "功率"
            case .cells: return "单体"
            case .temperature: return "温度"
            }
        }
        var icon: String {
            switch self {
            case .soc: return "battery.100"
            case .voltage: return "bolt.fill"
            case .current: return "wave.3.right"
            case .power: return "flame.fill"
            case .cells: return "square.grid.3x3.fill"
            case .temperature: return "thermometer.medium"
            }
        }
    }

    private static let enabledKey = "mirror.bmsOverlay.enabled"
    private static let positionKey = "mirror.bmsOverlay.position"
    private static let sizeKey = "mirror.bmsOverlay.size"
    private static let fieldsKey = "mirror.bmsOverlay.fields"

    static var enabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledKey) == nil { return false }
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var position: Position {
        get { Position(rawValue: UserDefaults.standard.string(forKey: positionKey) ?? "") ?? .topLeading }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: positionKey) }
    }

    static var size: Size {
        get { Size(rawValue: UserDefaults.standard.string(forKey: sizeKey) ?? "") ?? .regular }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: sizeKey) }
    }

    static var fields: Set<Field> {
        get {
            guard let raw = UserDefaults.standard.array(forKey: fieldsKey) as? [String], !raw.isEmpty else {
                return [.soc, .voltage, .current, .power]
            }
            return Set(raw.compactMap(Field.init(rawValue:)))
        }
        set {
            UserDefaults.standard.set(newValue.map(\.rawValue).sorted(), forKey: fieldsKey)
        }
    }

    static func isOn(_ field: Field) -> Bool { fields.contains(field) }

    static func toggle(_ field: Field) {
        var next = fields
        if next.contains(field) {
            guard next.count > 1 else { return }
            next.remove(field)
        } else {
            next.insert(field)
        }
        fields = next
    }
}
