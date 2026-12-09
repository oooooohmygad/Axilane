import Foundation

@main
struct ReplayRenderingContractsTests {
    static func main() {
        let valid = Data([0x67, 0x6C, 0x54, 0x46, 2, 0, 0, 0, 64, 0, 0, 0])
        precondition(GLBContainer.isValidHeader(valid, fileSize: 64))
        precondition(!GLBContainer.isValidHeader(valid, fileSize: 63))
        precondition(!GLBContainer.isValidHeader(Data("<html>error!".utf8), fileSize: 64))
        precondition(!GLBContainer.isValidHeader(Data(valid.prefix(4)), fileSize: 64))

        let ride = ReplayRouteWindow(edgeLengths: Array(repeating: 30, count: 13), breaks: [])
        precondition(ride.around(edge: 4, fraction: 0.5, behind: 35, ahead: 70) == 3..<7)
        precondition(ride.around(edge: 0, fraction: 0, behind: 35, ahead: 70) == 0..<3)
        precondition(ride.around(edge: 12, fraction: 1, behind: 35, ahead: 70) == 11..<13)
        let merged = ReplayRouteWindow(edgeLengths: [20, 20, 2_000, 20, 20], breaks: [3])
        precondition(merged.around(edge: 1, fraction: 0.5, behind: 90, ahead: 90) == 0..<2)
        precondition(merged.around(edge: 2, fraction: 0.5, behind: 90, ahead: 90).isEmpty)
        precondition(merged.around(edge: 3, fraction: 0.5, behind: 90, ahead: 90) == 3..<5)
        var prediction = ReplayProgressPrediction()
        prediction.record(from: 0.1, to: 0.1, at: 1, playing: true)
        prediction.record(from: 0.1, to: 0.11, at: 1.02, playing: true)
        precondition(prediction.progress(from: 0.11, at: 1.03) > 0.11)
        prediction.record(from: 0.11, to: 0.11, at: 1.03, playing: false)
        precondition(prediction.progress(from: 0.11, at: 30) == 0.11)
        prediction.record(from: 0.11, to: 0.3, at: 31, playing: false)
        precondition(prediction.progress(from: 0.3, at: 31.5) == 0.3)
        prediction.record(from: 0.3, to: 0.3, at: 32, playing: true)
        precondition(prediction.progress(from: 0.3, at: 32.01) == 0.3)
        let road = [ReplayRoadGeometry.Point(x: 0, y: 0), .init(x: 180, y: 0)]
        let recorded = [0.0, 60, 120, 180].map { ReplayRoadGeometry.Point(x: $0, y: 8) }
        let expected = recorded.map { ReplayRoadGeometry.Point(x: $0.x, y: 0) }
        precondition(ReplayRoadGeometry.align(recorded, to: road) == expected)
        precondition(ReplayRoadGeometry.align(recorded, to: Array(road.reversed())) == nil)
        let parallel = road.map { ReplayRoadGeometry.Point(x: $0.x, y: 16) }
        precondition(ReplayRoadGeometry.bestAlignment(recorded, candidates: [road, parallel]) == nil)
        let distant = road.map { ReplayRoadGeometry.Point(x: $0.x, y: 55) }
        precondition(ReplayRoadGeometry.bestAlignment(recorded, candidates: [distant, road]) == expected)
        let fork = [road[0], .init(x: 90, y: 70), road[1]]
        precondition(ReplayRoadGeometry.align(recorded, to: fork) == nil)
        print("Replay GLB, chase windows, pause/resume and road-alignment contracts passed")
    }
}
