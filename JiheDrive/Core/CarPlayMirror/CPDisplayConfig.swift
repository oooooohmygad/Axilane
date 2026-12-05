import Foundation

/// CarPlay 画面参数：配件识别（0x1D01）时声明给 iOS 的屏幕规格。
/// iOS 按此分辨率/帧率编码 CarPlay 画面，触控坐标映射同步使用。
/// 修改后需重新启动 CarPlay 会话生效。
/// 档位与校验规则：
/// 边长 320…3840 偶数、面积 ≤ 4K、帧率 30–60 步进 5、物理宽 100–400mm。
enum CPDisplayConfig {

    enum Resolution: String, CaseIterable, Identifiable {
        case p480 = "480P"
        case p720 = "720P"
        case p1080 = "1080P"
        case p1440 = "2K"

        var id: String { rawValue }
        /// 档位只当「像素预算」用：实际宽高 = 预算面积 × 所选比例
        var pixelBudget: Int {
            switch self {
            case .p480: return 800 * 480
            case .p720: return 1280 * 720
            case .p1080: return 1920 * 1080
            case .p1440: return 2560 * 1440
            }
        }
    }

    /// CarPlay 画面比例：声明给 iOS 后按此比例原生渲染主屏。
    /// 「仪表 32:15」= 极核 1024×480 同比例，投到仪表满屏无黑边；
    /// 16:9 是普通横屏车机比例，投到带鱼屏仪表会在两侧留黑。
    enum AspectRatio: String, CaseIterable, Identifiable {
        case dash3215 = "仪表 32:15"
        case r16_9 = "16:9"
        case r16_10 = "16:10"
        case r21_9 = "21:9"
        case r32_9 = "32:9"

        var id: String { rawValue }
        var ratio: Double {
            switch self {
            case .dash3215: return 32.0 / 15.0
            case .r16_9: return 16.0 / 9.0
            case .r16_10: return 16.0 / 10.0
            case .r21_9: return 21.0 / 9.0
            case .r32_9: return 32.0 / 9.0
            }
        }
    }

    /// 分辨率档位面积 + 比例 → 实际声明宽高：
    /// 高 = min(1080, 1920/比例, √(面积/比例))，下限 320。
    /// 宽高必须是 16 的倍数：CarPlay 走 H.264 宏块编码，非 16 对齐时 iPhone
    /// 会 SETUP 后立刻 TEARDOWN、永远不发 type 110 视频流（本地预览与仪表都会黑屏）。
    static func displaySize(pixelBudget: Int, ratio: Double) -> (width: Int, height: Int) {
        let aspect = min(max(ratio, 320.0 / 1080.0), 1920.0 / 320.0)
        let height = max(320, min(1080.0, 1920.0 / aspect, (Double(pixelBudget) / aspect).squareRoot()))
        let evenW = min(1920, max(320, Int(height * aspect / 2) * 2))
        let evenH = min(1080, max(320, Int(height / 2) * 2))
        return (align16(evenW, minimum: 320, maximum: 1920),
                align16(evenH, minimum: 320, maximum: 1080))
    }

    private static func align16(_ value: Int, minimum: Int, maximum: Int) -> Int {
        let snapped = (value / 16) * 16
        if snapped >= minimum { return min(maximum, snapped) }
        return min(maximum, ((minimum + 15) / 16) * 16)
    }

    enum FPS: Int, CaseIterable, Identifiable {
        case fps30 = 30
        case fps60 = 60

        var id: Int { rawValue }
        var title: String { "\(rawValue) FPS" }
    }

    /// CarPlay 白天/夜间外观：
    /// 跟随系统 = 识别信息里声明自动模式；白天/夜间 = 会话就绪后发 setNightMode 命令
    enum Appearance: Int, CaseIterable, Identifiable {
        case system = 0
        case light = 1
        case dark = 2

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .system: return "跟随系统"
            case .light: return "白天"
            case .dark: return "夜间"
            }
        }
    }

    /// CarPlay 主屏图标大小 = 声明的屏幕物理宽度（mm 越大图标越小）
    enum IconSize: Int, CaseIterable, Identifiable {
        case large = 125
        case normal = 200
        case small = 250
        case tiny = 300

        var id: Int { rawValue }
        /// 注意：rawValue 是毫米数（125/200/250/300），绝不能当数组下标用
        var title: String {
            switch self {
            case .large: return "大"
            case .normal: return "默认"
            case .small: return "较小"
            case .tiny: return "最小"
            }
        }
    }

    private static func string(_ key: String) -> String? {
        UserDefaults.standard.string(forKey: key)
    }
    private static func setString(_ key: String, _ value: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    // MARK: 分辨率 / 帧率

    private static let resolutionKey = "carplay.resolution"
    private static let fpsKey = "carplay.fps"
    private static let aspectKey = "carplay.aspect"

    /// CarPlay 画面比例：默认「仪表 32:15」，投极核仪表满屏无黑边
    static var aspect: AspectRatio {
        get { AspectRatio(rawValue: string(aspectKey) ?? "") ?? .dash3215 }
        set { setString(aspectKey, newValue.rawValue) }
    }

    static var resolution: Resolution {
        get { Resolution(rawValue: string(resolutionKey) ?? "") ?? .p720 }
        set { setString(resolutionKey, newValue.rawValue) }
    }
    static var fps: FPS {
        get { FPS(rawValue: UserDefaults.standard.integer(forKey: fpsKey)) ?? .fps30 }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: fpsKey) }
    }

    /// 本机 CarPlay 会话和手机预览固定用这一档。
    /// 设置里的分辨率 / 比例只改仪表投屏输出，不改这里。
    static let sessionWidth = 1024
    static let sessionHeight = 480

    /// 声明给 iOS、以及预览触控坐标系。始终是本机会话尺寸。
    static var width: Int { sessionWidth }
    static var height: Int { sessionHeight }

    /// 送到仪表的编码尺寸。由分辨率档和画面比例算出。
    static var castWidth: Int { declaredSize.width }
    static var castHeight: Int { declaredSize.height }

    private static var declaredSize: (width: Int, height: Int) {
        if aspect == .dash3215 {
            switch resolution {
            case .p480, .p720: return (1024, 480)
            case .p1080, .p1440: return (1536, 720)
            }
        }
        return displaySize(pixelBudget: resolution.pixelBudget, ratio: aspect.ratio)
    }
    /// 帧率规整（CarPlay 要求 30–60 步进 5，四舍五入）
    static var sanitizedFPS: Int {
        let clamped = min(60, max(30, fps.rawValue))
        return ((clamped - 30) + 2) / 5 * 5 + 30
    }

    // MARK: 外观

    private static let appearanceKey = "carplay.appearance"
    static var appearance: Appearance {
        get { Appearance(rawValue: UserDefaults.standard.integer(forKey: appearanceKey)) ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: appearanceKey) }
    }

    // MARK: 图标大小（屏幕物理宽度 mm）

    private static let iconSizeKey = "carplay.iconSizeMM"
    static var iconSize: IconSize {
        get { IconSize(rawValue: UserDefaults.standard.integer(forKey: iconSizeKey)) ?? .normal }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: iconSizeKey) }
    }
    static var widthPhysicalMM: Int { iconSize.rawValue }

    // MARK: 后台自动画中画

    private static let autoPiPKey = "carplay.autoPiP.background"
    /// 投屏中离开 App（回桌面/切后台）时自动弹画中画悬浮窗。默认关。
    static var autoPiPOnBackground: Bool {
        get { UserDefaults.standard.bool(forKey: autoPiPKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoPiPKey) }
    }

    // MARK: 极核仪表投屏参数

    /// 帧率档位与自动码率：
    /// 25/30/45/50/60 → 2.5/3/4.5/5/6 Mbps
    enum ZeehoFPS: Int, CaseIterable, Identifiable {
        case fps25 = 25
        case fps30 = 30
        case fps45 = 45
        case fps50 = 50
        case fps60 = 60

        var id: Int { rawValue }
        var title: String { "\(rawValue) FPS" }
        /// 自动码率 = 2.5Mbps × fps/25
        var autoBitrate: Int { 2_500_000 * rawValue / 25 }
    }

    enum ZeehoBitrate: Int, CaseIterable, Identifiable {
        case auto = 0
        case m6 = 6
        case m8 = 8
        case m12 = 12
        case m15 = 15
        case m18 = 18
        case m24 = 24
        case m30 = 30

        var id: Int { rawValue }
        var title: String { self == .auto ? "自动（随帧率）" : "\(rawValue) Mbit/s" }
        var bitsPerSecond: Int? { self == .auto ? nil : rawValue * 1_000_000 }
    }

    enum ZeehoProfile: Int, CaseIterable, Identifiable {
        case baseline = 0
        case main = 1

        var id: Int { rawValue }
        var title: String { self == .baseline ? "Baseline（兼容）" : "Main（更清晰）" }
    }

    private static let zeehoFPSKey = "zeeho.fps"
    private static let zeehoBitrateKey = "zeeho.bitrate"
    private static let zeehoProfileKey = "zeeho.encodeProfile"

    static var zeehoFPS: ZeehoFPS {
        get { ZeehoFPS(rawValue: UserDefaults.standard.integer(forKey: zeehoFPSKey)) ?? .fps25 }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: zeehoFPSKey) }
    }
    static var zeehoBitrate: ZeehoBitrate {
        get {
            // 默认自动（2.5Mbps × 帧率/25），手动档供拉高
            if UserDefaults.standard.object(forKey: zeehoBitrateKey) == nil { return .auto }
            return ZeehoBitrate(rawValue: UserDefaults.standard.integer(forKey: zeehoBitrateKey)) ?? .auto
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: zeehoBitrateKey) }
    }
    static var zeehoProfile: ZeehoProfile {
        get { ZeehoProfile(rawValue: UserDefaults.standard.integer(forKey: zeehoProfileKey)) ?? .baseline }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: zeehoProfileKey) }
    }

    /// 极核转码器实际使用的码率（bit/s）：固定档优先，否则随帧率自动
    static var zeehoEffectiveBitrate: Int {
        zeehoBitrate.bitsPerSecond ?? zeehoFPS.autoBitrate
    }
}
