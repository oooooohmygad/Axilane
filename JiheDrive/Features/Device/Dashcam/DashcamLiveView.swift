import SwiftUI
import AVFoundation
import CoreMedia
import CoreVideo

/// 记录仪实时画面预览：解码最新像素缓冲挂到 AVSampleBufferDisplayLayer，
/// CADisplayLink 按帧号去重喂数（与 CPVideoSurface 同链路）。
struct DashcamLiveView: UIViewRepresentable {
    let decoder: DashcamLiveDecoder
    let isLive: Bool

    func makeUIView(context: Context) -> DashcamSurfaceView {
        let view = DashcamSurfaceView()
        view.configure(decoder: decoder)
        return view
    }

    func updateUIView(_ view: DashcamSurfaceView, context: Context) {
        view.setStreaming(isLive)
    }
}

final class DashcamSurfaceView: UIView {
    override static var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    private var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    private var decoder: DashcamLiveDecoder?
    private var displayLink: CADisplayLink?
    private var lastFrame = -1

    func configure(decoder: DashcamLiveDecoder) {
        self.decoder = decoder
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
    }

    func setStreaming(_ streaming: Bool) {
        if streaming, displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        if !streaming, let link = displayLink {
            link.invalidate()
            displayLink = nil
            lastFrame = -1
            displayLayer.flush()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        displayLayer.frame = bounds
    }

    @objc private func tick() {
        guard let decoder, let snapshot = decoder.snapshot(), snapshot.frame != lastFrame else { return }
        lastFrame = snapshot.frame
        var format: CMFormatDescription?
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 25),
            presentationTimeStamp: CMTime(seconds: ProcessInfo.processInfo.systemUptime,
                                          preferredTimescale: 1_000),
            decodeTimeStamp: .invalid)
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: snapshot.buffer,
            formatDescriptionOut: &format) == noErr, let format else { return }
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: snapshot.buffer,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sample = sampleBuffer else { return }
        displayLayer.enqueue(sample)
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
    }
}
