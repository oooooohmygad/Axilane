import Foundation

/// Distance along the recording, bounded by the current ride segment.
struct ReplayRouteWindow {
    let edgeLengths: [Double]
    let breaks: Set<Int>

    func around(edge: Int, fraction: Double, behind: Double, ahead: Double) -> Range<Int> {
        guard edgeLengths.indices.contains(edge), !breaks.contains(edge + 1) else {
            return 0..<0
        }
        var first = edge
        var last = edge + 1
        var distanceBehind = edgeLengths[edge] * fraction
        var distanceAhead = edgeLengths[edge] * (1 - fraction)
        while first > 0, distanceBehind < behind, !breaks.contains(first) {
            first -= 1
            distanceBehind += edgeLengths[first]
        }
        while last < edgeLengths.count, distanceAhead < ahead, !breaks.contains(last + 1) {
            distanceAhead += edgeLengths[last]
            last += 1
        }
        return first..<last
    }
}
