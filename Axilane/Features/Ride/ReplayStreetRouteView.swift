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
    private let chaseWindow: ReplayRouteWindow
    private var visibleEdges: Range<Int>?

    init(map: MKMapView, track: ReplayTrackOverlay) {
        self.map = map
        coordinates = track.coordinates
        let segmentCount = max(track.coordinates.count - 1, 0)
        let lengths = zip(track.coordinates, track.coordinates.dropFirst()).map { start, end in
            MKMapPoint(start).distance(to: MKMapPoint(end))
        }
        chaseWindow = ReplayRouteWindow(edgeLengths: lengths, breaks: track.breaks)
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

    /// 跟随窗口要覆盖镜头能看到的整段路：窗口太窄时，车已经开过去而路线还没画出来，
    /// 表现为“车模跑到路线前面”。前视距离留足，缓存边索引变化才不会太晚。
    func showChase(edge: Int, fraction: Double, following: Bool) {
        let edges = following
            ? chaseWindow.around(edge: edge, fraction: fraction, behind: 90, ahead: 420)
            : nil
        guard visibleEdges != edges else { return }
        visibleEdges = edges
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
        // 路线按屏幕投影绘制：车一动就重算投影，不能只等 visibleMapRect 回调，
        // 否则镜头平滑跟随时路线会比车模慢半拍。
        setNeedsDisplay()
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
            let sectionEdges = section.points.lowerBound..<(section.points.upperBound - 1)
            let edges = visibleEdges.map { sectionEdges.clamped(to: $0) } ?? sectionEdges
            guard !edges.isEmpty else { continue }
            var previous = map.convert(coordinates[edges.lowerBound], toPointTo: self)
            for edge in edges {
                let nextIndex = edge + 1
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
        for path in paths where !path.isEmpty {
            context.addPath(path)
        }
        context.setLineWidth(6.5)
        context.setStrokeColor(UIColor.black.withAlphaComponent(0.38).cgColor)
        context.strokePath()
        context.setLineWidth(4)
        for (path, color) in zip(paths, palette) where !path.isEmpty {
            context.addPath(path)
            context.setStrokeColor(color.cgColor)
            context.strokePath()
        }
    }

    private static func isOutside(_ start: CGPoint, _ end: CGPoint, screen: CGRect) -> Bool {
        (start.x < screen.minX && end.x < screen.minX) ||
        (start.x > screen.maxX && end.x > screen.maxX) ||
        (start.y < screen.minY && end.y < screen.minY) ||
        (start.y > screen.maxY && end.y > screen.maxY)
    }
}
