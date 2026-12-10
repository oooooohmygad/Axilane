import Foundation
import Combine

/// 仪表与 CarPlay 共用的「投屏目标」选择。
///
/// 需求：两边必须是同一个选择——在仪表里选了极核 6.2 寸，
/// CarPlay 侧也要同步成同一项；「自动适配」也要在两边同样生效。
/// 因此不做两套偏好，只保留这一个持久化来源。
@MainActor
final class InstrumentTargetStore: ObservableObject {
    static let shared = InstrumentTargetStore()

    /// 选择的目标 id；`auto` 表示按仪表上报的尺寸自动适配。
    static let automaticID = "auto"

    @Published private(set) var targetID: String

    private static let key = "axilane.instrument.target"
    /// 旧键：仅用于一次性迁移，之后不再读写
    private static let legacyKey = "mirror.zeeho.model"

    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: Self.key) {
            targetID = saved
        } else if let legacy = defaults.string(forKey: Self.legacyKey) {
            // 迁移旧选择，并映射到新 id 空间
            targetID = Self.migratedID(from: legacy)
            defaults.set(targetID, forKey: Self.key)
        } else {
            targetID = Self.automaticID
        }
    }

    var isAutomatic: Bool { targetID == Self.automaticID }

    /// 当前选择对应的显示规格；`auto` 时返回 nil，由调用方按上报尺寸解析。
    var profile: ZeehoMirrorLink.DisplayProfile? {
        guard !isAutomatic else { return nil }
        return Self.profile(for: targetID)
    }

    var displayName: String {
        if isAutomatic { return "自动适配" }
        return InstrumentTargetRegistry.target(id: targetID)?.model
            ?? Self.fallbackName(for: targetID)
    }

    func select(_ id: String) {
        guard id != targetID else { return }
        targetID = id
        UserDefaults.standard.set(id, forKey: Self.key)
    }

    // MARK: - id 解析

    /// 菜单项：自动适配 + 注册表里全部目标（未实现的也列出，但由界面标注状态）。
    static var menuItems: [(id: String, title: String, subtitle: String, implemented: Bool)] {
        var items: [(String, String, String, Bool)] = [
            (automaticID, "自动适配", "按仪表上报的尺寸自动选择", true)
        ]
        for group in InstrumentTargetRegistry.groupedByBrand {
            for t in group.items {
                let title = "\(t.brand) \(t.model)"
                items.append((t.id, title, "\(t.sizeText) · \(t.transport.title) · \(t.codec.title)", t.implemented))
            }
        }
        return items
    }

    static func profile(for id: String) -> ZeehoMirrorLink.DisplayProfile? {
        switch id {
        // 极核
        case "zeeho62": return .zeeho62
        case "zeeho62New": return .zeeho62New
        case "zeehoAE6": return .zeehoAE6
        case "zeehoAE3": return .zeehoAE3
        case "zeehoSEPlus": return .zeehoSEPlus
        // 台铃
        case "tailing43": return .tailing43
        case "tailing7": return .tailing7
        default: return nil
        }
    }

    private static func fallbackName(for id: String) -> String {
        if let p = profile(for: id) { return p.name }
        return id
    }

    private static func migratedID(from legacy: String) -> String {
        if legacy == automaticID { return automaticID }
        if profile(for: legacy) != nil { return legacy }
        return automaticID
    }
}
