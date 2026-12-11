import Foundation
import Combine

/// 续航自学习服务：把实时遥测与 GPS 里程接成学习样本。
///
/// 触发条件按用户要求：**车辆运行时才计算**。
/// - 车辆运行 = 车速 > 0（GPS 有有效速度且大于静止阈值）
/// - 每掉 1% 电量就贡献一个「该段跑了多少公里」的样本
/// - 停车/熄火只暂停，不清空本段累计，避免等红灯把样本切碎
@MainActor
final class RangeLearningService: ObservableObject {
    static let shared = RangeLearningService()

    /// 当前预估剩余续航（km）。为 nil 表示样本不足，界面应回退到官方续航。
    @Published private(set) var remainingRangeKm: Double?
    /// 当前预估满电续航（km）
    @Published private(set) var totalRangeKm: Double?
    /// 学习样本数，供设置页展示置信度
    @Published private(set) var sampleCount: Int = 0

    /// 静止判定：低于该速度视为停车，暂停累计
    private static let movingThresholdKmh = 1.0
    /// 两次遥测间隔超过该值时丢弃（切后台/断连）
    private static let maximumSampleGap: TimeInterval = 5
    /// 电量变化达到该幅度才结算一个样本
    private static let socStepPercent = 1.0

    private var learner: RangeLearner
    private var vin: String = ""

    // 本段累计
    private var segmentStartKm: Double = 0
    private var segmentStartSOC: Double?
    private var lastSOC: Double?
    private var lastSampleAt: TimeInterval?
    private var lastDistanceKm: Double = 0
    private var isRunning = false
    /// 最近一次采样速度（km/h），供预测选桶
    private var currentSpeedKmh: Double = 0

    private var cancellables: Set<AnyCancellable> = []

    private init() {
        learner = RangeLearner(vin: "")
    }

    /// 绑定当前车辆。换车后重新加载该车的学习档案。
    func bind(vin: String) {
        guard vin != self.vin else { return }
        self.vin = vin
        learner = RangeLearner(vin: vin)
        resetSegment()
        refreshPublished()
    }

    /// 供遥测链路每帧调用。
    /// - Parameters:
    ///   - socPercent: 当前电量百分比
    ///   - distanceKm: 累计里程（GPS 行程统计的当前值）
    ///   - speedKmh: 当前车速
    ///   - now: 采样时刻
    func ingest(socPercent: Double?, distanceKm: Double, speedKmh: Double, now: TimeInterval) {
        let moving = speedKmh > Self.movingThresholdKmh

        // 停车：保留本段累计，只停表
        guard moving else {
            lastSampleAt = nil
            isRunning = false
            publishRange(socPercent: socPercent)
            return
        }

        if !isRunning {
            isRunning = true
            if segmentStartSOC == nil {
                segmentStartSOC = socPercent
                segmentStartKm = distanceKm
            }
        }

        currentSpeedKmh = speedKmh
        defer { lastSampleAt = now; lastDistanceKm = distanceKm }

        // 里程只增不减；出现回退说明统计被清零，重开一段
        if distanceKm < lastDistanceKm {
            resetSegment()
            segmentStartSOC = socPercent
            segmentStartKm = distanceKm
            lastSOC = socPercent
            return
        }

        guard let socPercent else {
            publishRange(socPercent: nil)
            return
        }

        if lastSOC == nil {
            lastSOC = socPercent
            if segmentStartSOC == nil {
                segmentStartSOC = socPercent
                segmentStartKm = distanceKm
            }
        }

        // 掉电达到 1% 就结算样本
        if let startSOC = segmentStartSOC,
           let startKm = Optional(segmentStartKm),
           startSOC - socPercent >= Self.socStepPercent {
            let usedSOC = startSOC - socPercent
            let covered = distanceKm - startKm
            learner.observeSOCSegment(distanceKm: covered, socUsedPercent: usedSOC,
                                           speedKmh: speedKmh)
            sampleCount = Int(learner.profile.learnedKm)
            // 下一段从当前点重新计
            segmentStartSOC = socPercent
            segmentStartKm = distanceKm
            refreshPublished()
        }

        lastSOC = socPercent
        publishRange(socPercent: socPercent)
    }

    private func publishRange(socPercent: Double?) {
        totalRangeKm = learner.totalRangeKm
        if let socPercent {
            remainingRangeKm = learner.remainingRangeKm(socPercent: socPercent,
                                                     speedKmh: currentSpeedKmh)
        } else {
            remainingRangeKm = nil
        }
    }

    private func refreshPublished() {
        totalRangeKm = learner.totalRangeKm
        sampleCount = Int(learner.profile.learnedKm)
        remainingRangeKm = nil
    }

    private func resetSegment() {
        segmentStartKm = 0
        segmentStartSOC = nil
        lastSOC = nil
        lastSampleAt = nil
        lastDistanceKm = 0
        isRunning = false
        currentSpeedKmh = 0
    }

    /// 当前车辆的学习档案（供设置页展示）
    var profile: RangeLearner.Profile { learner.profile }
}
