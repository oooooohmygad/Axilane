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
        // With nominalVelocity set, main-thread hiccups must not zero out velocity or stall playback.
        prediction.setNominalVelocity(0.02)
        prediction.record(from: 0.3, to: 0.3, at: 32.5, playing: true)
        let advanced = prediction.progress(from: 0.3, at: 32.6)
        precondition(abs(advanced - 0.302) < 1e-6)
        prediction.setNominalVelocity(0)
        prediction.record(from: 0.302, to: 0.302, at: 32.6, playing: false)
        precondition(prediction.progress(from: 0.302, at: 34) == 0.302)
        print("Replay GLB validation, continuous chase windows and pause/resume passed")
    }
}
