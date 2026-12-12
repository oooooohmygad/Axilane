import Foundation
import CoreVideo
import CoreImage
import CoreGraphics

/// Polaris-owned GPU resources. Independent of CarPlay and Ninebot transport types.
/// Shared immutable resources keep the original output color space and black canvas.
enum PolarisProjectionRenderResources {
    static let compositor = CIContext(options: [.cacheIntermediates: false])
    static let colorSpace = CGColorSpaceCreateDeviceRGB()
    static let blackCanvas = CIImage(color: .black)
}

private struct PolarisRenderResourceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// One size-specific pool per render consumer. A bounded allocation threshold
/// prevents backlog growth without ever overwriting a retained pixel buffer.
final class PolarisRenderBufferPool {
    private let lock = NSLock()
    private var pool: CVPixelBufferPool?
    private var size: (width: Int, height: Int)?

    func acquire(width: Int, height: Int) throws -> CVPixelBuffer {
        lock.lock()
        defer { lock.unlock() }
        if pool == nil || size?.width != width || size?.height != height {
            let attributes: [CFString: Any] = [
                kCVPixelBufferWidthKey: width,
                kCVPixelBufferHeightKey: height,
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
            ]
            var replacement: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(kCFAllocatorDefault, nil,
                                                  attributes as CFDictionary, &replacement)
            guard status == kCVReturnSuccess, let replacement else {
                throw PolarisRenderResourceError("创建缩放缓冲池失败（\(status)）")
            }
            pool = replacement
            size = (width, height)
        }
        guard let pool else { throw PolarisRenderResourceError("缩放缓冲池不可用") }
        var buffer: CVPixelBuffer?
        let limits = [kCVPixelBufferPoolAllocationThresholdKey: 4] as CFDictionary
        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
            kCFAllocatorDefault, pool, limits, &buffer)
        guard status == kCVReturnSuccess, let buffer else {
            throw PolarisRenderResourceError("获取缩放画面失败（\(status)）")
        }
        return buffer
    }

    func reset() {
        lock.lock()
        pool = nil
        size = nil
        lock.unlock()
    }
}
