import Foundation
import CoreImage
import CoreGraphics

/// An immutable HUD image and its bounded canvas-size cache.
/// Independent of the Jihe view/configuration types and Ninebot transport.
final class PolarisOverlayPlacementCache: @unchecked Sendable {
    private let overlayImage: CIImage
    private let corner: PolarisOverlayCorner
    private let widthRatio: CGFloat
    private let marginRatio: CGFloat
    private let point: CGPoint?
    private let placementLock = NSLock()
    private var placements: [(size: CGSize, image: CIImage)] = []

    init(image: CGImage, corner: PolarisOverlayCorner, widthRatio: CGFloat,
         marginRatio: CGFloat, point: CGPoint?) {
        overlayImage = CIImage(cgImage: image)
        self.corner = corner
        self.widthRatio = widthRatio
        self.marginRatio = marginRatio
        self.point = point
    }

    func placedOverlay(canvasWidth: CGFloat, canvasHeight: CGFloat) -> CIImage {
        let size = CGSize(width: canvasWidth, height: canvasHeight)
        placementLock.lock()
        defer { placementLock.unlock() }
        if let existing = placements.first(where: { $0.size == size }) { return existing.image }
        let geometry = PolarisOverlayPlacement.resolve(imageSize: overlayImage.extent.size,
            canvasSize: size, corner: corner, widthRatio: widthRatio, marginRatio: marginRatio, point: point)
        let placed = overlayImage
            .transformed(by: CGAffineTransform(scaleX: geometry.scale, y: geometry.scale))
            .transformed(by: CGAffineTransform(translationX: geometry.origin.x, y: geometry.origin.y))
        if placements.count == 2 { placements.removeFirst() }
        placements.append((size, placed))
        return placed
    }
}
