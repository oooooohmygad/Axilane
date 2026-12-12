import Foundation

/// Smooths consecutive playback ticks without advancing a paused or stalled replay.
struct ReplayProgressPrediction {
    private var velocity: Double = 0
    private var sampledAt: TimeInterval?
    /// 已知的标称进度速度（progress/秒）。回放速率是确定的，
    /// 用标称值可以避免逐帧差分噪声被放大成车模抖动。
    private var nominalVelocity: Double = 0

    mutating func setNominalVelocity(_ value: Double) {
        nominalVelocity = max(0, value)
    }

    mutating func record(from previous: Double, to current: Double, at time: TimeInterval, playing: Bool) {
        guard playing else {
            sampledAt = nil
            velocity = 0
            return
        }
        if nominalVelocity > 0 {
            // 已知标称播放速率时直接锁定，避免主线程偶发掉帧把 velocity 清零造成“卡住→突进”
            velocity = nominalVelocity
            sampledAt = time
            return
        }
        if let sampledAt {
            let interval = time - sampledAt
            let delta = current - previous
            if interval > 0.002, interval < 0.25, delta >= 0, delta < 0.08 {
                let target = delta / interval
                velocity += (target - velocity) * 0.4
            } else {
                velocity = 0
            }
        }
        sampledAt = time
    }

    func progress(from current: Double, at time: TimeInterval) -> Double {
        guard let sampledAt else { return current }
        let cap = nominalVelocity > 0 ? 0.16 : 0.08
        let elapsed = min(cap, max(0, time - sampledAt))
        return min(1, max(0, current + velocity * elapsed))
    }
}
