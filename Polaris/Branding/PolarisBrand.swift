// POLARIS Kinetic P brand identity and motion timing tokens.
import UIKit

/// Independent product identity, shared by upstream integration adapters.
enum PolarisBrand {
    static let name = "POLARIS"
    static let graphite = UIColor(red: 6/255, green: 13/255, blue: 24/255, alpha: 1)
    static let iceCyan = UIColor(red: 125/255, green: 211/255, blue: 252/255, alpha: 1)
    static let blue = UIColor(red: 56/255, green: 189/255, blue: 248/255, alpha: 1)
    static let sapphire = UIColor(red: 29/255, green: 78/255, blue: 216/255, alpha: 1)
    static let cyan = UIColor(red: 103/255, green: 232/255, blue: 249/255, alpha: 1)
    static let silver = UIColor(red: 226/255, green: 236/255, blue: 247/255, alpha: 1)
    static let white = UIColor(red: 255/255, green: 255/255, blue: 255/255, alpha: 1)

    static let groupRadius: CGFloat = 20
    static let iconRadius: CGFloat = 10
    static let iconSize: CGFloat = 36
    static let controlHeight: CGFloat = 48
    static let markSize: CGFloat = 168
    static let captionSize: CGFloat = 20
    static let captionTracking: CGFloat = 5.5
    static let captionGap: CGFloat = 18
    static let centerOffset: CGFloat = 30

    // 5-stage EV DRL startup timing (ms)
    static let slitIgnitionMs: CGFloat = 240
    static let traceDelayMs: CGFloat = 110
    static let traceDrawMs: CGFloat = 310
    static let traceFadeMs: CGFloat = 520
    static let markDelayMs: CGFloat = 320
    static let revealMs: CGFloat = 280
    static let sweepDelayMs: CGFloat = 540
    static let sweepDurationMs: CGFloat = 340
    static let captionDelayMs: CGFloat = 720
    static let holdMs: CGFloat = 1260
    static let dismissMs: CGFloat = 240
    static let reducedHoldMs: CGFloat = 400
    static let reducedDismissMs: CGFloat = 150

    /// Exact 100x100 normalized contours of the 2-part Kinetic P emblem matching BrandMark.png.
    static let contours: [[CGPoint]] = [
        // Blade 1: slanted speed pillar
        [
            .init(x: 35.6, y: 29.5),
            .init(x: 19.0, y: 86.7),
            .init(x: 35.2, y: 79.0),
            .init(x: 46.5, y: 40.4)
        ],
        // Blade 2: cantilevered upper-right aerodynamic wing
        [
            .init(x: 26.0, y: 13.1),
            .init(x: 47.9, y: 35.3),
            .init(x: 66.3, y: 43.3),
            .init(x: 65.3, y: 45.3),
            .init(x: 47.5, y: 53.9),
            .init(x: 43.3, y: 68.4),
            .init(x: 79.6, y: 49.7),
            .init(x: 82.8, y: 40.0),
            .init(x: 80.7, y: 35.6)
        ]
    ]
}
