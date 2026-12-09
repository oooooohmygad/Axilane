import Foundation

/// Smooths consecutive playback ticks without advancing a paused or stalled replay.
struct ReplayProgressPrediction {
    private var velocity: Double = 0
    private var sampledAt: TimeInterval?

    mutating func record(from previous: Double, to current: Double, at time: TimeInterval, playing: Bool) {
        guard playing else {
            sampledAt = nil
            velocity = 0
            return
        }
        if let sampledAt {
            let interval = time - sampledAt
            let delta = current - previous
            if interval > 0.002, interval < 0.25, delta >= 0, delta < 0.08 {
                velocity += (delta / interval - velocity) * 0.4
            } else {
                velocity = 0
            }
        }
        sampledAt = time
    }

    func progress(from current: Double, at time: TimeInterval) -> Double {
        guard let sampledAt else { return current }
        let elapsed = min(0.08, max(0, time - sampledAt))
        return min(1, max(0, current + velocity * elapsed))
    }
}
