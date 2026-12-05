import SwiftUI

/// 车辆主视觉主题：默认透明 + 动态视频目录
struct VehicleTheme: Identifiable, Hashable {
    let id: String
    let name: String
    let desc: String
    let colors: [Color]
    let posterURL: URL?
    /// 云端动态主题视频；有值时英雄区循环播放，而不是只贴封面
    let videoURL: URL?

    var isDefault: Bool { id.isEmpty }
    var hasVideo: Bool { videoURL != nil }

    init(
        id: String,
        name: String,
        desc: String,
        colors: [Color],
        posterURL: URL? = nil,
        videoURL: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.desc = desc
        self.colors = colors
        self.posterURL = posterURL
        self.videoURL = videoURL
    }

    static func == (lhs: VehicleTheme, rhs: VehicleTheme) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum VehicleThemeCatalog {
    static let all: [VehicleTheme] = [
        VehicleTheme(
            id: "",
            name: "默认",
            desc: "纯净背景",
            colors: [Color(hex: 0x07203D), Color(hex: 0x0A4A8A), Color(hex: 0x0B6BCB)]
        ),
                VehicleTheme(
            id: "20116083852203072",
            name: "竹篮",
            desc: "动漫场景 · 小白",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_12_01_file/20116081645016128_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_12_01_file/20116081645016128.mp4")
        ),
        VehicleTheme(
            id: "20035262548563008",
            name: "樱花",
            desc: "二次元 · 动漫少女",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_16_file/20035214207505472_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_16_file/20035214207505472.mp4")
        ),
        VehicleTheme(
            id: "19994514082125376",
            name: "树皮",
            desc: "多彩花卉 · 树洞",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_09_file/19994512537835072_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_09_file/19994512537835072.mp4")
        ),
        VehicleTheme(
            id: "20041224813696064",
            name: "蓝天",
            desc: "DeepSeek拟人 · Q版",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_17_file/20041193258964032_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_17_file/20041193258964032.mp4")
        ),
        VehicleTheme(
            id: "20058657591612992",
            name: "暗调",
            desc: "二次元 · 原神",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_20_file/20058655908124224_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_20_file/20058655908124224.mp4")
        ),
        VehicleTheme(
            id: "19999230980478016",
            name: "奶蛙",
            desc: "3D渲染 · 国风",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_10_file/19999228594050112_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_10_file/19999228594050112.mp4")
        ),
        VehicleTheme(
            id: "20119234849035328",
            name: "积云",
            desc: "二次元风景 · 孤树",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_12_01_file/20119233599198272_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_12_01_file/20119233599198272.mp4")
        ),
        VehicleTheme(
            id: "20099872884479552",
            name: "白玫瑰",
            desc: "Denia · 二次元",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_28_file/20099869742749248_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_28_file/20099869742749248.mp4")
        ),
        VehicleTheme(
            id: "20085808715290176",
            name: "山坡",
            desc: "动漫场景 · 卡通形象",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_25_file/20085802634466880_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_25_file/20085802634466880.mp4")
        ),
        VehicleTheme(
            id: "20080160480318528",
            name: "剑客",
            desc: "二次元 · 冷峻",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_24_file/20080157594310208_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_24_file/20080157594310208.mp4")
        ),
        VehicleTheme(
            id: "20114393992549952",
            name: "标语",
            desc: "人民有信仰 · 党徽",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_30_file/20114388547491392_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_30_file/20114388547491392.mp4")
        ),
        VehicleTheme(
            id: "19994563181958720",
            name: "治愈",
            desc: "仰拍视角 · 夏日",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_09_file/19994560478402112_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_09_file/19994560478402112.mp4")
        ),
        VehicleTheme(
            id: "17350028719345024",
            name: "海浪",
            desc: "海景 · 海边休闲",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_07_30_file/17349970275978624_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_07_30_file/17349970275978624.mp4")
        ),
        VehicleTheme(
            id: "17603706209619328",
            name: "雨夜",
            desc: "城市街道 · 樱花",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_09_13_file/17603631453228416_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_09_13_file/17603631453228416.mp4")
        ),
        VehicleTheme(
            id: "17316142863142272",
            name: "嘘",
            desc: "文字环绕 · 日向雏田",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_07_24_file/17316054854192512_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_07_24_file/17316054854192512.mp4")
        ),
        VehicleTheme(
            id: "17944275928993152",
            name: "机甲",
            desc: "机动战士 · 机械",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_11_12_file/17944210915446144_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_11_12_file/17944210915446144.mp4")
        ),
        VehicleTheme(
            id: "20121864283182144",
            name: "暗黑",
            desc: "二次元少女 · 原神",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_12_02_file/20121857629049920_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_12_02_file/20121857629049920.mp4")
        ),
        VehicleTheme(
            id: "20041224814744640",
            name: "宇宙",
            desc: "deepseek · Q版",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_17_file/20041209403298880_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_17_file/20041209403298880.mp4")
        ),
        VehicleTheme(
            id: "18302660491070848",
            name: "剑光",
            desc: "光影 · 发光武器",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_01_14_file/18302658823376256_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_01_14_file/18302658823376256.mp4")
        ),
        VehicleTheme(
            id: "20040034153419840",
            name: "二次元",
            desc: "冬日暖阳 · 冬日雪景",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_17_file/20040002649216064_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_17_file/20040002649216064.mp4")
        ),
        VehicleTheme(
            id: "20123668177179712",
            name: "泪痣",
            desc: "动漫少女 · 十字架耳饰",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_12_02_file/20123625729315904_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_12_02_file/20123625729315904.mp4")
        ),
        VehicleTheme(
            id: "19439962905072512",
            name: "旗帜",
            desc: "中国国旗 · 五星红旗",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_08_03_file/19439930291606400_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_08_03_file/19439930291606400.mp4")
        ),
        VehicleTheme(
            id: "19910204705690688",
            name: "梦幻眼眸",
            desc: "特写 · 蓝瞳",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_10_25_file/19910199397471296_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_10_25_file/19910199397471296.mp4")
        ),
        VehicleTheme(
            id: "19027185103557504",
            name: "自嘲熊",
            desc: "湖水 · 治愈",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_05_22_file/19027183998751616_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_05_22_file/19027183998751616.mp4")
        ),
        VehicleTheme(
            id: "19932199181571136",
            name: "02 · Darling",
            desc: "发光文字 · 漫画墙",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_10_29_file/19932194811892800_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_10_29_file/19932194811892800.mp4")
        ),
        VehicleTheme(
            id: "19933035341960256",
            name: "冰系剑光",
            desc: "蓝发少女 · 雪花",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_10_29_file/19933034239317056_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_10_29_file/19933034239317056.mp4")
        ),
        VehicleTheme(
            id: "19011384588225920",
            name: "黑发少女",
            desc: "暗黑 · 紫瞳",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_05_19_file/19011374796426624_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_05_19_file/19011374796426624.mp4")
        ),
        VehicleTheme(
            id: "19311107908391808",
            name: "轻松熊",
            desc: "水面 · 治愈",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_07_11_file/19311104283923328_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_07_11_file/19311104283923328.mp4")
        ),
        VehicleTheme(
            id: "19929546270070336",
            name: "DeepSeek鲸鱼娘",
            desc: "夜景 · 梦幻",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_10_29_file/19929530689082944_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_10_29_file/19929530689082944.mp4")
        ),
        VehicleTheme(
            id: "17587336854097280",
            name: "红瞳眨眼",
            desc: "特写 · 黑发",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_09_10_file/17587334530977152_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_09_10_file/17587334530977152.mp4")
        ),
        VehicleTheme(
            id: "19275700262818688",
            name: "女剑客",
            desc: "寒光 · 长剑",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_07_05_file/19275656733938560_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_07_05_file/19275656733938560.mp4")
        ),
        VehicleTheme(
            id: "19724934231577472",
            name: "绫波丽",
            desc: "EVA · 红瞳",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_09_22_file/19724921082172288_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_09_22_file/19724921082172288.mp4")
        ),
        VehicleTheme(
            id: "18907507980946816",
            name: "若叶睦",
            desc: "BanG Dream · 黑白",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_05_01_file/18907462026579328_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_05_01_file/18907462026579328.mp4")
        ),
        VehicleTheme(
            id: "19694820209611648",
            name: "猫咪侧脸",
            desc: "清冷 · 黑长直",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_09_17_file/19694818000393088_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_09_17_file/19694818000393088.mp4")
        ),
        VehicleTheme(
            id: "17440900285189504",
            name: "白发红瞳",
            desc: "眨眼 · 灵眸",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_08_15_file/17440897608437120_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_08_15_file/17440897608437120.mp4")
        ),
        VehicleTheme(
            id: "17429951965482368",
            name: "雪景少女",
            desc: "蓝色围巾 · 冬季",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_08_13_file/17429942183382400_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_08_13_file/17429942183382400.mp4")
        ),
        VehicleTheme(
            id: "17900783299841408",
            name: "海绵宝宝",
            desc: "月下 · 篝火野营",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_11_04_file/17900700706917760_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_11_04_file/17900700706917760.mp4")
        ),
        VehicleTheme(
            id: "17562640137178496",
            name: "水中02",
            desc: "国家队 · 粉发",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_09_06_file/17562632008355200_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_09_06_file/17562632008355200.mp4")
        ),
        VehicleTheme(
            id: "17683913501166976",
            name: "雨天帽衫",
            desc: "红瞳 · 蓝色帽衫",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_09_27_file/17683817619574144_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_09_27_file/17683817619574144.mp4")
        ),
        VehicleTheme(
            id: "18793775318551936",
            name: "风铃公主",
            desc: "鬼刀 · 国漫",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_04_11_file/18793670881955200_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_04_11_file/18793670881955200.mp4")
        ),
        VehicleTheme(
            id: "17900783298792832",
            name: "红眼光效",
            desc: "暗黑 · 霓虹",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_11_04_file/17900694833909120_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_11_04_file/17900694833909120.mp4")
        ),
        VehicleTheme(
            id: "20027266056868928",
            name: "搞怪金发",
            desc: "呆毛 · 广场",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_11_15_file/20027259216090176_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_11_15_file/20027259216090176.mp4")
        ),
        VehicleTheme(
            id: "17792047438220672",
            name: "山野田野",
            desc: "蓝天 · 草地",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_10_16_file/17791927566847360_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_10_16_file/17791927566847360.mp4")
        ),
        VehicleTheme(
            id: "19275700269241216",
            name: "大树下",
            desc: "夏日绿荫 · 晴天",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2026_07_05_file/19275695366493056_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2026_07_05_file/19275695366493056.mp4")
        ),
        VehicleTheme(
            id: "17603706208308608",
            name: "蜡笔小新",
            desc: "荷塘 · 夏日",
            colors: [Color(hex: 0x0B1A16), Color(hex: 0x1E3A4A)],
            posterURL: URL(string: "https://img.haowallpaper.com/cache_file/2025_09_13_file/17603628614929792_s240q80.webp"),
            videoURL: URL(string: "https://img.haowallpaper.com/pre_cache_file/2025_09_13_file/17603628614929792.mp4")
        ),

    ]

    /// 仅动态视频主题（主题商城）
    static var videoThemes: [VehicleTheme] {
        all.filter { $0.hasVideo }
    }

    static func theme(id: String) -> VehicleTheme {
        all.first(where: { $0.id == id }) ?? all[0]
    }
}

/// 当前主题（UserDefaults 持久化）
/// 命名空间：video / photo / 空（默认）/ 云端视频主题 id
@MainActor
final class ThemeStore: ObservableObject {
    static let videoID = "video"
    static let photoID = "photo"

    @Published var selectedID: String {
        didSet { UserDefaults.standard.set(selectedID, forKey: Self.key) }
    }

    private static let key = "jihe.vehicle.backdrop"

    init() {
        let stored = UserDefaults.standard.string(forKey: Self.key) ?? ""
        // 程序动态（a-）和内置渐变（w- / g-）已下线，旧选择回到默认
        if stored.hasPrefix("a-") || stored.hasPrefix("w-") || stored.hasPrefix("g-") {
            selectedID = ""
            UserDefaults.standard.set("", forKey: Self.key)
        } else {
            selectedID = stored
        }
    }

    var current: VehicleTheme { VehicleThemeCatalog.theme(id: selectedID) }

    var selection: BackdropSelection {
        switch selectedID {
        case Self.videoID: return .video
        case Self.photoID: return .photo
        default:
            return .theme(VehicleThemeCatalog.theme(id: selectedID))
        }
    }

    /// 英雄区实际播放的视频：本地「我的视频」或云端主题 mp4
    func resolvedVideoURL(local: URL?) -> URL? {
        switch selection {
        case .video: return local
        case .theme(let theme): return theme.videoURL
        default: return nil
        }
    }

    var displayName: String {
        switch selection {
        case .video: return "我的视频"
        case .photo: return "我的照片"
        case .theme(let theme): return theme.name
        }
    }

    func select(_ id: String) {
        selectedID = id
    }
}
