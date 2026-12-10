import Foundation

/// 统一的投屏目标目录：仪表「仪表尺寸」与 CarPlay「输出设置 → 车型」共用这一份。
///
/// 目录 = 基础仪表型号（九号/极核，来自运行时库）+ 扩展目标（台铃、摩托车等）。
/// 两侧都枚举本目录，因此菜单条目、分组与顺序必然一致。
enum InstrumentDisplayCatalog {
    struct Entry: Identifiable, Hashable {
        /// 共享选择使用的稳定 id
        let id: String
        /// 菜单显示名
        let title: String
        /// 分组标题（品牌）
        let group: String
        /// 仪表渲染所用基础型号的 rawValue（运行时库只有这几种面板）
        let baseModelRawValue: String
        /// 镜像输出规格；nil 表示该目标不走镜像链路
        let mirrorTargetID: String?

        var isExtended: Bool { mirrorTargetID != id }
    }

    /// 九号/极核基础型号：渲染与镜像都直接对应。
    private static let baseEntries: [Entry] = [
        Entry(id: "5inch", title: "九号 5 寸", group: "九号",
              baseModelRawValue: "5inch", mirrorTargetID: nil),
        Entry(id: "4.3inch", title: "九号 4.3 寸（实验）", group: "九号",
              baseModelRawValue: "4.3inch", mirrorTargetID: nil),
        Entry(id: "7inch", title: "九号 7 寸（实验）", group: "九号",
              baseModelRawValue: "7inch", mirrorTargetID: nil),
        Entry(id: "zeeho6.2inch", title: "极核 6.2 寸（实验）", group: "极核",
              baseModelRawValue: "zeeho6.2inch", mirrorTargetID: "zeeho62"),
        Entry(id: "zeehoae3", title: "极核 AE3 5 寸（实验）", group: "极核",
              baseModelRawValue: "zeehoae3", mirrorTargetID: "zeehoAE3"),
    ]

    /// 扩展目标：台铃与摩托车。仪表侧借用最接近的基础型号渲染，
    /// 镜像侧使用各自登记的输出规格。
    private static let extendedEntries: [Entry] = [
        // 台铃
        Entry(id: "tailing43", title: "台铃 4.3 寸", group: "台铃",
              baseModelRawValue: "4.3inch", mirrorTargetID: "tailing43"),
        Entry(id: "tailing7", title: "台铃 7 寸", group: "台铃",
              baseModelRawValue: "7inch", mirrorTargetID: "tailing7"),
        // 摩托车：镜像规格登记在目标表里，协议实现前先作为可选目标列出
        Entry(id: "cfmoto800MTX", title: "春风 800MT-X", group: "摩托车",
              baseModelRawValue: "7inch", mirrorTargetID: nil),
        Entry(id: "cfmoto5", title: "春风 5 寸", group: "摩托车",
              baseModelRawValue: "5inch", mirrorTargetID: nil),
        Entry(id: "kove800X", title: "凯越 800X 硬汉", group: "摩托车",
              baseModelRawValue: "7inch", mirrorTargetID: nil),
        Entry(id: "hondaNS150GX", title: "本田 NS150GX", group: "摩托车",
              baseModelRawValue: "7inch", mirrorTargetID: nil),
        Entry(id: "zontesRT150E", title: "赛科龙 RT150E 竖屏", group: "摩托车",
              baseModelRawValue: "5inch", mirrorTargetID: nil),
        Entry(id: "zontes150D", title: "升仕 150D", group: "摩托车",
              baseModelRawValue: "5inch", mirrorTargetID: nil),
    ]

    static let allEntries: [Entry] = baseEntries + extendedEntries

    static func entry(id: String) -> Entry? {
        allEntries.first { $0.id == id }
    }

    /// 按分组返回，供两个菜单直接使用（分组标题 + 条目顺序一致）。
    static var grouped: [(group: String, entries: [Entry])] {
        var order: [String] = []
        var buckets: [String: [Entry]] = [:]
        for e in allEntries {
            if buckets[e.group] == nil { order.append(e.group) }
            buckets[e.group, default: []].append(e)
        }
        return order.map { ($0, buckets[$0] ?? []) }
    }

    /// 仪表侧渲染应使用的基础型号 rawValue。
    static func baseModelRawValue(for id: String) -> String? {
        entry(id: id)?.baseModelRawValue
    }

    /// 镜像侧显示规格 id（可能为 nil）。
    static func mirrorTargetID(for id: String) -> String? {
        entry(id: id)?.mirrorTargetID
    }
}
