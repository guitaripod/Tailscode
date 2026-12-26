import CoreImage
import UIKit

/// What a picture leaves of itself behind an empty stage: its colours and none of its lines, so no word or
/// face in it is ever read through the ones on top.
@MainActor
enum StudioGlow {
    private static let side: CGFloat = 96
    private static let blur: Double = 14
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// The picture a hundred pixels across and blurred there, which costs a frame nothing.
    static func of(_ picture: CGImage) -> UIImage {
        let whole = CIImage(cgImage: picture)
        let scale = side / max(whole.extent.width, whole.extent.height, 1)
        let small = whole.transformed(by: CGAffineTransform(scaleX: scale, y: scale), highQualityDownsample: true)
        let soft = small.clampedToExtent().applyingGaussianBlur(sigma: blur)
        guard let drawn = context.createCGImage(soft, from: small.extent.integral) else {
            return UIImage(cgImage: picture)
        }
        return UIImage(cgImage: drawn)
    }
}
