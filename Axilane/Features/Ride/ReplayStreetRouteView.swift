import MapKit
import UIKit

/// Draw the recorded route in the map's projected screen coordinates without
/// registering an MKOverlay, so native elevation and buildings stay visible.
final class ReplayStreetRouteView: UIView {
    private struct Section {
        let points: Range<Int>
        let mapBounds: MKMapRect
    }

    let cursor = ReplayCursorView(annotation: nil, reuseIdentifier: nil)
    private weak var map: MKMapView?
    private let coordinates: [CLLocationCoordinate2D]
    private let segmentTones: [Int?]
    private let sections: [Section]

    init(map: MKMapView, track: ReplayTrackOverlay) {
        self.map = map
        coordinates = track.coordinates
        let segmentCount = max(track.coordinates.count - 1, 0)
        segmentTones = (0..<segmentCount).map {
            track.breaks.contains($0 + 1) ? nil : ReplayTrackRenderer.tone(at: $0, route: track)
        }
        sections = stride(from: 0, to: segmentCount, by: 96).map { first in
            let last = min(first + 96, segmentCount)
            let points = first..<(last + 1)
            var region = MKMapRect.null
            for index in points {
                let point = MKMapPoint(track.coordinates[index])
                region = region.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
            }
            return Section(points: points, mapBounds: region)
        }
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        contentMode = .redraw
        addSubview(cursor)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 追车窗口：本实现直接在 draw 里按可见矩形绘制全部路段，
    /// 不需要按里程裁剪，所以这里只在地图投影变化后请求重绘。
    func showChase(edge: Int, fraction: Double, following: Bool) {
        setNeedsDisplay()
    }

    func repositionCursor(at coordinate: CLLocationCoordinate2D) {
        guard let map else { return }
        let point = map.convert(coordinate, toPointTo: self)
        let visible = point.x.isFinite && point.y.isFinite && bounds.insetBy(dx: -80, dy: -80).contains(point)
        cursor.isHidden = !visible
        if visible {
            cursor.center = CGPoint(x: point.x + cursor.centerOffset.x, y: point.y + cursor.centerOffset.y)
        }
    }

    override func draw(_ rect: CGRect) {
        guard let map, let context = UIGraphicsGetCurrentContext() else { return }
        let visible = map.visibleMapRect
        guard !visible.isNull, visible.size.width.isFinite, visible.size.height.isFinite else { return }
        let margin = min(max(visible.size.width, visible.size.height) * 0.15, 100_000)
        let nearby = visible.insetBy(dx: -margin, dy: -margin)
        let screen = bounds.insetBy(dx: -12, dy: -12)
        let palette = ReplayMap.Coordinator.palette
        let paths = palette.map { _ in CGMutablePath() }
        for section in sections where section.mapBounds.intersects(nearby) {
            var previous = map.convert(coordinates[section.points.lowerBound], toPointTo: self)
            for nextIndex in section.points.dropFirst() {
                let next = map.convert(coordinates[nextIndex], toPointTo: self)
                defer { previous = next }
                guard let tone = segmentTones[nextIndex - 1],
                      previous.x.isFinite, previous.y.isFinite, next.x.isFinite, next.y.isFinite,
                      !Self.isOutside(previous, next, screen: screen) else { continue }
                paths[tone].move(to: previous)
                paths[tone].addLine(to: next)
            }
        }

        context.setLineCap(.round)
        context.setLineJoin(.round)

        // 底衬：统一深色描边，让浅色底图上的轨迹也有轮廓。
        context.saveGState()
        context.setLineWidth(6.5)
        context.setStrokeColor(UIColor.black.withAlphaComponent(0.38).cgColor)
        for path in paths where !path.isEmpty {
            context.addPath(path)
            context.strokePath()
        }
        context.restoreGState()

        // 彩色层：每个色带单独描边。strokePath 会消费掉当前路径，
        // 因此每轮必须重新 addPath，且不能跨轮累积。
        context.saveGState()
        context.setLineWidth(4)
        for (path, color) in zip(paths, palette) where !path.isEmpty {
            context.addPath(path)
            context.setStrokeColor(color.cgColor)
            context.strokePath()
        }
        context.restoreGState()
    }

    private static func isOutside(_ start: CGPoint, _ end: CGPoint, screen: CGRect) -> Bool {
        (start.x < screen.minX && end.x < screen.minX) ||
        (start.x > screen.maxX && end.x > screen.maxX) ||
        (start.y < screen.minY && end.y < screen.minY) ||
        (start.y > screen.maxY && end.y > screen.maxY)
    }
}
