import MapKit

/// Best-effort alignment against the same map provider used by the replay.
@MainActor
enum ReplayRoadMatcher {
    static func align(_ coordinates: [CLLocationCoordinate2D], breaks: [Int]) async -> [CLLocationCoordinate2D]? {
        let limits = [0] + Set(breaks.filter { $0 > 0 && $0 < coordinates.count }).sorted() + [coordinates.count]
        var result = coordinates
        var changed = false
        for (start, end) in zip(limits, limits.dropFirst()).prefix(4) {
            if Task.isCancelled { return nil }
            guard let matched = await alignSegment(Array(coordinates[start..<end])) else { continue }
            result.replaceSubrange(start..<end, with: matched)
            changed = true
        }
        return changed ? result : nil
    }

    private static func alignSegment(_ coordinates: [CLLocationCoordinate2D]) async -> [CLLocationCoordinate2D]? {
        guard (4...2_000).contains(coordinates.count),
              coordinates.allSatisfy(CLLocationCoordinate2DIsValid),
              let start = coordinates.first, let end = coordinates.last,
              MKMapPoint(start).distance(to: MKMapPoint(end)) >= 70 else { return nil }
        let points = coordinates.map(MKMapPoint.init)
        let distances = zip(points, points.dropFirst()).map { start, end in start.distance(to: end) }
        guard distances.reduce(0, +) <= 8_000, (distances.max() ?? 0) <= 160 else { return nil }

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        let directions = MKDirections(request: request)
        let response = await withTaskCancellationHandler {
            try? await directions.calculate()
        } onCancel: {
            Task { @MainActor in directions.cancel() }
        }
        guard !Task.isCancelled, let routes = response?.routes else { return nil }

        let origin = MKMapPoint(start)
        let scale = MKMetersPerMapPointAtLatitude(start.latitude)
        func local(_ point: MKMapPoint) -> ReplayRoadGeometry.Point {
            ReplayRoadGeometry.Point(x: (point.x - origin.x) * scale, y: (point.y - origin.y) * scale)
        }
        let candidates = routes.prefix(3).compactMap { route -> [ReplayRoadGeometry.Point]? in
            let polyline = route.polyline
            guard (2...2_500).contains(polyline.pointCount) else { return nil }
            let vertices = polyline.points()
            return (0..<polyline.pointCount).map { local(vertices[$0]) }
        }
        guard let matched = ReplayRoadGeometry.bestAlignment(points.map(local), candidates: candidates) else { return nil }
        return matched.map { MKMapPoint(x: origin.x + $0.x / scale, y: origin.y + $0.y / scale).coordinate }
    }
}
