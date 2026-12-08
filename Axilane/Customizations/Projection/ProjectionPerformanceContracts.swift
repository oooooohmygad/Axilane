import Foundation

/// Pixel-visible HUD content, independent of raw measurement noise and timestamps.
/// A nil line is hidden; an empty or placeholder line remains visible.
struct DashboardOverlayContentIdentity: Equatable {
    let connected: Bool
    let status: String
    let accent: String
    let showsSOC: Bool
    let soc: Int?
    let metrics: String?
    let controller: String?
    let footer: String?
}

/// Identity of one browser preview JPEG, including the overlay and requested quality.
/// Video frame number alone is insufficient: a stationary video can have a live HUD.
struct DashboardPreviewJPEGIdentity: Equatable {
    let frame: Int
    let overlayRevision: UUID?
    let quality: Double
}

/// One nonzero opaque ticket per encoder submission. Access under the encoder condition lock.
/// Invalidation and late callbacks cannot complete a later submission.
struct DashboardEncodeTickets {
    private var sequence: UInt = 0
    private(set) var active: UInt?

    mutating func begin() -> UInt {
        sequence &+= 1
        if sequence == 0 { sequence = 1 }
        active = sequence
        return sequence
    }

    func accepts(_ ticket: UInt) -> Bool { active == ticket }

    mutating func cancel() { active = nil }
}

/// Queue accounting counts actual queued/running work, including retired generations.
/// The caller serializes admission, enqueue, reset and completion under one lock.
struct DashboardDecodeBacklog {
    let limit: Int
    private(set) var pending = 0
    private(set) var generation: UInt = 0
    private(set) var needsKeyframe = false

    mutating func admit(isKeyframe: () -> Bool) -> UInt? {
        guard pending < limit else {
            needsKeyframe = true
            return nil
        }
        if needsKeyframe {
            guard isKeyframe() else { return nil }
            needsKeyframe = false
        }
        pending += 1
        return generation
    }

    func accepts(_ value: UInt) -> Bool { generation == value }

    mutating func finish() {
        precondition(pending > 0, "Unbalanced decoder queue completion")
        pending -= 1
    }

    mutating func reset() {
        generation &+= 1
        // Old queued jobs still occupy capacity until they actually exit.
        needsKeyframe = false
    }
}
