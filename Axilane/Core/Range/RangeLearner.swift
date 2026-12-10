import Foundation

/// 自学习续航：用骑行中实测的「里程 + 能耗」反推单位能耗，
/// 再由单位能耗推算总续航与剩余续航。
///
/// 设计要点：
/// - 能耗优先用 BMS 的功率积分（电压 × 电流），这是物理测量值；
///   没有 BMS 时退回接口下发的 `energyWh`。
/// - 单位能耗按车辆（VIN）分别记忆，换车不会互相污染。
/// - 学习值在样本不足时不用，避免早期给出离谱数字。
/// - 与历史值做指数平滑，避免单次异常行程把续航打得忽高忽低。
struct RangeLearner {
    /// 每个 VIN 的学习档案
    struct Profile: Codable {
        /// 学习到的电池可用能量（Wh）
        var packEnergyWh: Double = 0
        /// 历史单位能耗（Wh/km）
        var rateWhPerKm: Double = 0
        /// 参与学习的行程数
        var rideSamples: Int = 0
        /// 累计学习里程（km），用于判断置信度
        var learnedKm: Double = 0
        /// 每 1% 电量可行驶公里数（用户模型：行驶 1% 就学习 1% 的公里数）
        var kmPerPercent: Double = 0
        var updatedAt: TimeInterval = 0

        var hasUsableModel: Bool {
            rideSamples >= Self.minimumSamples && rateWhPerKm > 0
        }

        static let minimumSamples = 3
        static let minimumKm = 5.0
    }

    /// 单位能耗的合理区间（Wh/km）。超出视为异常样本（充电、推车、忘记结束行程等）
    private static let plausibleRate = 4.0...120.0
    /// 学习到的可用能量相对标称值的允许偏差
    private static let capacityTolerance = 0.30
    /// 历史单位能耗的指数平滑系数：新样本权重
    private static let rateSmoothing = 0.30
    /// 电池可用能量每次修正的权重（比单位能耗更保守）
    private static let capacitySmoothing = 0.15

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

    /// 用一段完整行程喂样本。
    /// - Parameters:
    ///   - distanceKm: 该段实际里程
    ///   - energyWh: 该段实际能耗（BMS 功率积分优先）
    ///   - socUsed: 该段消耗的 SOC 百分比（0–100），用于标定电池可用能量
    ///   - nominalPackWh: 电池标称能量，用于限定学习范围
    mutating func observe(distanceKm: Double, energyWh: Double,
                          socUsed: Double? = nil,
                          nominalPackWh: Double? = nil) {
        guard distanceKm >= 0.2, energyWh > 0 else { return }
        let rate = energyWh / distanceKm
        guard Self.plausibleRate.contains(rate) else { return }

        if profile.rateWhPerKm <= 0 {
            profile.rateWhPerKm = rate
        } else {
            profile.rateWhPerKm += (rate - profile.rateWhPerKm) * Self.rateSmoothing
        }

        if let socUsed, socUsed >= 3, let nominalPackWh, nominalPackWh > 0 {
            let measured = energyWh / (socUsed / 100)
            // 只在物理合理范围内采信，防止 SOC 跳变污染
            if measured > nominalPackWh * (1 - Self.capacityTolerance),
               measured < nominalPackWh * (1 + Self.capacityTolerance) {
                if profile.packEnergyWh <= 0 {
                    profile.packEnergyWh = measured
                } else {
                    profile.packEnergyWh += (measured - profile.packEnergyWh) * Self.capacitySmoothing
                }
            }
        } else if profile.packEnergyWh <= 0, let nominalPackWh, nominalPackWh > 0 {
            // 没有 SOC 变化数据时，先用标称值兜底，后续有样本会被修正
            profile.packEnergyWh = nominalPackWh
        }

        profile.rideSamples += 1
        profile.learnedKm += distanceKm
        profile.updatedAt = Date().timeIntervalSince1970
        save()
    }

    /// 按「消耗的电量百分比」学习：行驶了多少公里、掉了多少电量。
    ///
    /// 这是最小可用的自学习粒度——车辆运行中每掉 1% 电量即可贡献一个样本，
    /// 不需要等整段行程结束。满电总续航 = 每 1% 公里数 × 100。
    mutating func observeSOCSegment(distanceKm: Double, socUsedPercent: Double) {
        guard distanceKm >= 0.05, socUsedPercent >= 0.5, socUsedPercent <= 40 else { return }
        let perPercent = distanceKm / socUsedPercent
        guard perPercent > 0.05, perPercent < 20 else { return }
        if profile.kmPerPercent <= 0 {
            profile.kmPerPercent = perPercent
        } else {
            profile.kmPerPercent += (perPercent - profile.kmPerPercent) * Self.rateSmoothing
        }
        profile.updatedAt = Date().timeIntervalSince1970
        save()
    }

    /// 由「每 1% 公里数」推算的满电总续航；样本不足返回 nil。
    var socBasedTotalRangeKm: Double? {
        guard profile.kmPerPercent > 0 else { return nil }
        return profile.kmPerPercent * 100
    }

    /// 由当前电量推算的剩余续航。
    func socBasedRemainingRangeKm(socPercent: Double) -> Double? {
        guard profile.kmPerPercent > 0, socPercent > 0 else { return nil }
        return profile.kmPerPercent * min(socPercent, 100)
    }

    // MARK: - 预测

    /// 预计总续航（满电）。样本不足返回 nil，由调用方回退到官方续航。
    var estimatedTotalRangeKm: Double? {
        guard profile.hasUsableModel || profile.learnedKm >= Profile.minimumKm,
              profile.rateWhPerKm > 0, profile.packEnergyWh > 0 else { return nil }
        return profile.packEnergyWh / profile.rateWhPerKm
    }

    /// 由剩余能量推算剩余续航。
    func remainingRangeKm(remainingEnergyWh: Double) -> Double? {
        guard profile.rateWhPerKm > 0, remainingEnergyWh > 0 else { return nil }
        return remainingEnergyWh / profile.rateWhPerKm
    }

    /// 用「本次骑行实测单位能耗」即时修正的剩余续航。
    ///
    /// 用户期望的行为：先用本次骑行的里程与耗电算出这段路的单位能耗，
    /// 再据此推算总续航，最后折算剩余续航。
    /// - Parameters:
    ///   - remainingEnergyWh: 当前剩余能量（BMS 剩余容量 × 电压 或 SOC × 可用能量）
    ///   - liveRateWhPerKm: 本次骑行实测单位能耗
    ///   - liveWeight: 实测值权重（0–1），里程越长越可信
    func liveRemainingRangeKm(remainingEnergyWh: Double,
                              liveRateWhPerKm: Double,
                              liveWeight: Double) -> Double? {
        guard remainingEnergyWh > 0, liveRateWhPerKm > 0 else { return nil }
        let base = profile.rateWhPerKm > 0 ? profile.rateWhPerKm : liveRateWhPerKm
        let w = min(max(liveWeight, 0), 1)
        let rate = base * (1 - w) + liveRateWhPerKm * w
        guard Self.plausibleRate.contains(rate) else { return nil }
        return remainingEnergyWh / rate
    }

    /// 用本次实测单位能耗推算的总续航（满电）。
    func liveTotalRangeKm(liveRateWhPerKm: Double, liveWeight: Double) -> Double? {
        guard profile.packEnergyWh > 0, liveRateWhPerKm > 0 else { return nil }
        let base = profile.rateWhPerKm > 0 ? profile.rateWhPerKm : liveRateWhPerKm
        let w = min(max(liveWeight, 0), 1)
        let rate = base * (1 - w) + liveRateWhPerKm * w
        guard Self.plausibleRate.contains(rate) else { return nil }
        return profile.packEnergyWh / rate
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

    /// 本次实测单位能耗；里程太短时为 nil（防止除以小里程得出离谱值）
    var liveRateWhPerKm: Double? {
        guard distanceKm >= Self.minimumKm, energyWh > 0 else { return nil }
        let rate = energyWh / distanceKm
        return (4.0...120.0).contains(rate) ? rate : nil
    }

    /// 实测值权重：里程越长越可信，2 km 起算，20 km 达到 1
    var liveWeight: Double {
        min(max((distanceKm - Self.minimumKm) / 18.0, 0), 1)
    }

    static let minimumKm = 2.0

    mutating func addDistance(_ km: Double) {
        guard km > 0, km < 5 else { return }   // 单次跳变超过 5 km 视为定位异常
        distanceKm += km
    }

    /// 用一次功率采样累计能耗。调用频率应与遥测刷新一致。
    /// - Parameters:
    ///   - voltage: 总电压 V
    ///   - current: 电流 A（放电为正，充电为负；充电不计入骑行能耗）
    ///   - at: 采样时刻
    mutating func addPowerSample(voltage: Double, current: Double, at time: TimeInterval) {
        defer { lastSampleAt = time }
        guard voltage > 1, current > 0, let lastSampleAt else { return }
        let dt = time - lastSampleAt
        // 采样间隔异常（切后台、断连重连）不计入，避免把空档算成能耗
        guard dt > 0, dt < 5 else { return }
        energyWh += voltage * current * dt / 3600
    }

    mutating func reset() {
        distanceKm = 0
        energyWh = 0
        lastSampleAt = nil
    }
}
