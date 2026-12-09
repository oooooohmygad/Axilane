import Foundation

enum ReplayRoadGeometry {
    struct Point: Equatable {
        let x: Double
        let y: Double

        func distance(to other: Self) -> Double {
            hypot(other.x - x, other.y - y)
        }

        func interpolated(to other: Self, fraction: Double) -> Self {
            Self(x: x + (other.x - x) * fraction, y: y + (other.y - y) * fraction)
        }
    }

    private struct Projection {
        let point: Point
        let distance: Double
        let travel: Double
    }

    static func bestAlignment(_ recorded: [Point], candidates: [[Point]]) -> [Point]? {
        let ranked = candidates.compactMap { road -> (points: [Point], error: Double)? in
            guard let points = align(recorded, to: road) else { return nil }
            return (points, meanDistance(recorded, points))
        }.sorted { $0.error < $1.error }
        guard let best = ranked.first else { return nil }
        if ranked.count > 1 {
            let runnerUp = ranked[1]
            if runnerUp.error - best.error < 4, meanDistance(best.points, runnerUp.points) > 5 {
                return nil
            }
        }
        return best.points
    }

    private static func meanDistance(_ a: [Point], _ b: [Point]) -> Double {
        zip(a, b).reduce(0.0) { $0 + $1.0.distance(to: $1.1) } / Double(a.count)
    }

    /// Coordinates supplied to this method are local meters.
    static func align(_ recorded: [Point], to road: [Point]) -> [Point]? {
        guard recorded.count >= 4, road.count >= 2,
              let first = recorded.first, let last = recorded.last,
              let roadFirst = road.first, let roadLast = road.last,
              first.distance(to: roadFirst) <= 35, last.distance(to: roadLast) <= 35 else { return nil }

        var lengths = [0.0]
        for (start, end) in zip(road, road.dropFirst()) {
            lengths.append((lengths.last ?? 0) + start.distance(to: end))
        }
        let originalLength = zip(recorded, recorded.dropFirst()).reduce(0.0) {
            $0 + $1.0.distance(to: $1.1)
        }
        let roadLength = lengths.last ?? 0
        guard originalLength >= 80, (0.75...1.25).contains(roadLength / originalLength) else { return nil }

        var previous: Projection?
        var totalOffset = 0.0
        var matched: [Point] = []
        matched.reserveCapacity(recorded.count)
        for (index, point) in recorded.enumerated() {
            guard let match = nearest(point, on: road, lengths: lengths),
                  match.distance <= 32 else { return nil }
            if let prior = previous {
                let movement = recorded[index - 1].distance(to: point)
                let advance = match.travel - prior.travel
                // Reject wrong-way routes, jumps between parallel lanes and corner shortcuts.
                guard advance >= -5, advance <= movement * 1.6 + 12 else { return nil }
                matched.append(advance < 0 ? prior.point : match.point)
                if advance >= 0 { previous = match }
            } else {
                matched.append(match.point)
                previous = match
            }
            totalOffset += match.distance
        }
        guard totalOffset / Double(recorded.count) <= 18 else { return nil }
        return matched
    }

    private static func nearest(_ point: Point, on road: [Point], lengths: [Double]) -> Projection? {
        var best: Projection?
        for index in 0..<(road.count - 1) {
            let start = road[index]
            let end = road[index + 1]
            let dx = end.x - start.x
            let dy = end.y - start.y
            let squared = dx * dx + dy * dy
            guard squared > 0 else { continue }
            let fraction = min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / squared))
            let projected = start.interpolated(to: end, fraction: fraction)
            let offset = point.distance(to: projected)
            if offset < (best?.distance ?? .infinity) {
                best = Projection(point: projected, distance: offset, travel: lengths[index] + sqrt(squared) * fraction)
            }
        }
        return best
    }
}
