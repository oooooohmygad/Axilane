import Foundation

/// 自学习续航：按速度分桶学习「每 1% 电量可行驶多少公里」。
///
/// 为什么分桶：能耗随速度非线性增长（风阻 ∝ v²），全局一个数字会在
/// 快速路严重高估续航、低速严重低估。分桶后每个速度区间独立学习，
/// 预测时用速度加权，得到贴合个人骑行习惯的续航。
///
/// 设计要点：
/// - 桶边界软切（线性插值），避免 24.9/25.1 km/h 数字突变
/// - 每桶累计 ≥3 km 才独立预测，不足回退到全局值
/// - 指数平滑，新样本权重 0.25
/// - 按车辆（VIN）记忆，换车不互相污染
struct RangeLearner {
    /// 每个 VIN 的学习档案
    struct Profile: Codable {
        /// 每桶累计学习里程（km），用于判断置信度
        var bucketKm: [Double] = Array(repeating: 0, count: Profile.bucketCount)
        /// 每桶的「每 1% 电量可行驶公里数」
        var bucketKmPerPercent: [Double?] = Array(repeating: nil, count: Profile.bucketCount)
        /// 全局回退值（所有桶都没数据时用）
        var globalKmPerPercent: Double? = nil
        /// 累计学习里程
        var learnedKm: Double = 0
        var updatedAt: TimeInterval = 0

        static let bucketCount = 5

        /// 是否有任何桶可用
        var hasAnyBucket: Bool {
            bucketKmPerPercent.contains(where: { $0 != nil })
        }

        /// 全局是否可用
        var hasGlobal: Bool { globalKmPerPercent != nil }

        static let minimumBucketKm = 3.0
        static let minimumGlobalKm = 5.0
    }

    /// 桶边界（km/h）：[0,15,25,35,45,+]
    static let bucketEdges: [Double] = [0, 15, 25, 35, 45, 200]

    /// 每 1% 公里数的合理区间。超出视为异常（充电、推车、忘记结束行程）
    private static let plausiblePerPercent = 0.05...20.0
    /// 指数平滑系数
    private static let smoothing = 0.25

    private static let keyPrefix = "axilane.range.profile."

    private(set) var profile: Profile
    private let vin: String

    init(vin: String) {
        self.vin = vin
        if let data = UserDefaults.standard.data(forKey: Self.keyPrefix + vin),
           let saved = try? JSONDecoder().decode(Profile.self, from: data) {
            profile = saved
        } else {
            profile = Profile()
        }
    }

    // MARK: - 学习

    /// 按速度分桶学习：行驶了多少公里、掉了多少电量。
    ///
    /// 车辆运行中每掉 1% 电量即贡献一个样本，不需要等整段行程结束。
    /// 里程按速度归属到对应桶，各自独立更新。
    mutating func observeSOCSegment(distanceKm: Double, socUsedPercent: Double,
                                   speedKmh: Double) {
        guard distanceKm >= 0.05, socUsedPercent >= 0.5, socUsedPercent <= 40 else { return }
        let perPercent = distanceKm / socUsedPercent
        guard Self.plausiblePerPercent.contains(perPercent) else { return }

        // 该段里程按速度分到桶（速度未知时归入全局）
        guard speedKmh.isFinite, speedKmh >= 0 else {
            updateGlobal(perPercent: perPercent, distanceKm: distanceKm)
            return
        }
        let index = Self.bucketIndex(for: speedKmh)
        updateBucket(index: index, perPercent: perPercent, distanceKm: distanceKm)

        profile.learnedKm += distanceKm
        profile.updatedAt = Date().timeIntervalSince1970
        save()
    }

    /// 更新单个桶（软边界：按最近桶权重分摊）
    private mutating func updateBucket(index: Int, perPercent: Double, distanceKm: Double) {
        // 桶中心速度，用于软边界分摊
        let center = Self.bucketCenter(index)
        let nextCenter = index + 1 < Self.bucketEdges.count - 1
            ? Self.bucketCenter(index + 1) : Double.infinity

        // 当前速度离哪边更近就在哪边加权
        let wHere: Double
        if nextCenter == .infinity {
            wHere = 1
        } else {
            let dHere = abs(center - Self.bucketCenterSpeed(index))
            let dNext = abs(nextCenter - Self.bucketCenterSpeed(index))
            wHere = dNext / (dHere + dNext + 0.001)
        }
        let wNext = 1 - wHere

        // 主桶更新
        smoothBucket(index: index, perPercent: perPercent, weight: wHere)
        profile.bucketKm[index] += distanceKm * wHere
        // 次桶也更新（软边界）
        if index + 1 < Profile.bucketCount {
            smoothBucket(index: index + 1, perPercent: perPercent, weight: wNext)
            profile.bucketKm[index + 1] += distanceKm * wNext
        }
    }

    private mutating func smoothBucket(index: Int, perPercent: Double, weight: Double) {
        guard weight > 0.01 else { return }
        let current = profile.bucketKmPerPercent[index]
        if current == nil, profile.bucketKm[index] >= Profile.minimumBucketKm {
            profile.bucketKmPerPercent[index] = perPercent
        } else if let current {
            let w = weight * Self.smoothing
            profile.bucketKmPerPercent[index] = current + (perPercent - current) * w
        }
    }

    private mutating func updateGlobal(perPercent: Double, distanceKm: Double) {
        if profile.globalKmPerPercent == nil, profile.learnedKm >= Profile.minimumGlobalKm {
            profile.globalKmPerPercent = perPercent
        } else if let g = profile.globalKmPerPercent {
            profile.globalKmPerPercent = g + (perPercent - g) * Self.smoothing
        }
        profile.learnedKm += distanceKm
    }

    /// 桶中心速度（软边界用）
    private static func bucketCenter(_ index: Int) -> Double {
        guard index < Self.bucketEdges.count - 1 else { return Self.bucketEdges.last! }
        return (Self.bucketEdges[index] + Self.bucketEdges[index + 1]) / 2
    }

    /// 桶 i 的代表速度（桶中心）
    private static func bucketCenterSpeed(_ index: Int) -> Double {
        bucketCenter(index)
    }

    /// 速度 → 桶下标
    static func bucketIndex(for speedKmh: Double) -> Int {
        for i in 0..<Profile.bucketCount {
            if speedKmh < Self.bucketEdges[i + 1] { return i }
        }
        return Profile.bucketCount - 1
    }

    // MARK: - 预测

    /// 由当前电量与速度推算剩余续航（km）。
    ///
    /// - Parameters:
    ///   - socPercent: 当前电量百分比
    ///   - speedKmh: 当前速度（用于选桶）；nil 表示未知，回退全局
    func remainingRangeKm(socPercent: Double, speedKmh: Double?) -> Double? {
        guard socPercent > 0 else { return nil }
        guard let rate = Self.rate(at: speedKmh, profile: profile) else { return nil }
        return rate * min(socPercent, 100)
    }

    /// 满电总续航（km）
    var totalRangeKm: Double? {
        guard let rate = Self.rate(at: nil, profile: profile) else { return nil }
        return rate * 100
    }

    /// 选定学习速率：每 1% 电量可行驶公里数。
    ///
    /// 速度已知且该桶有足够样本 → 用该桶；
    /// 否则回退到「已有样本最多」的桶；都没有 → nil。
    private static func rate(at speedKmh: Double?, profile: Profile) -> Double? {
        // 速度未知：用样本最充足的桶（最可信的全局估计）
        guard let speedKmh else {
            if let global = profile.globalKmPerPercent { return global }
            return bestBucket(profile: profile)
        }
        let index = bucketIndex(for: speedKmh)
        // 软边界：与相邻桶插值
        let here = profile.bucketKmPerPercent[index]
        let next = index + 1 < Profile.bucketCount ? profile.bucketKmPerPercent[index + 1] : nil
        let prev = index > 0 ? profile.bucketKmPerPercent[index - 1] : nil

        let hereValid = here != nil && profile.bucketKm[index] >= Profile.minimumBucketKm
        let nextValid = next != nil && profile.bucketKm[index + 1] >= Profile.minimumBucketKm
        let prevValid = prev != nil && profile.bucketKm[index - 1] >= Profile.minimumBucketKm

        if hereValid, nextValid {
            // 插值
            let center = bucketCenter(index)
            let nextCenter = bucketCenter(index + 1)
            let ratio = (speedKmh - center) / (nextCenter - center)
            let w = min(max(ratio, 0), 1)
            return here! * (1 - w) + next! * w
        }
        if hereValid { return here }
        if prevValid, here == nil { return prev }
        if nextValid { return next }
        // 该桶样本不足 → 回退到全局或最充足桶
        if let global = profile.globalKmPerPercent { return global }
        return bestBucket(profile: profile)
    }

    /// 样本最充足的桶（作为全局回退）
    private static func bestBucket(profile: Profile) -> Double? {
        var bestIndex = -1
        var bestKm = -1.0
        for i in 0..<Profile.bucketCount {
            if profile.bucketKmPerPercent[i] != nil, profile.bucketKm[i] > bestKm {
                bestKm = profile.bucketKm[i]
                bestIndex = i
            }
        }
        guard bestIndex >= 0 else { return nil }
        return profile.bucketKmPerPercent[bestIndex]
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        UserDefaults.standard.set(data, forKey: Self.keyPrefix + vin)
    }
}

/// 骑行途中的能耗与里程累积，产出「本次实测单位能耗」。
struct RideEnergyAccumulator {
    /// 累计里程（km）
    private(set) var distanceKm: Double = 0
    /// 累计能耗（Wh）
    private(set) var energyWh: Double = 0
    private var lastSampleAt: TimeInterval?

    static let minimumKm = 2.0

    mutating func addDistance(_ km: Double) {
        guard km > 0, km < 5 else { return }
        distanceKm += km
    }

    mutating func addPowerSample(voltage: Double, current: Double, at time: TimeInterval) {
        defer { lastSampleAt = time }
        guard voltage > 1, current > 0, let lastSampleAt else { return }
        let dt = time - lastSampleAt
        guard dt > 0, dt < 5 else { return }
        energyWh += voltage * current * dt / 3600
    }

    mutating func reset() {
        distanceKm = 0
        energyWh = 0
        lastSampleAt = nil
    }
}
