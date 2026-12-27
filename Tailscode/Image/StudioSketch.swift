import TailscodeCore
import UIKit

/// Where a sketch becomes a bitmap. A frame arrives on the socket's queue and is decoded there,
/// ready to draw, so the main thread never pays for a decode between two refreshes — and a frame
/// larger than a sketch can honestly be is dropped rather than decoded, because the machine bounds
/// them to a few hundred pixels and anything bigger is not one.
enum StudioSketch {
    static let ceiling = 4 * 1024 * 1024

    static func decode(_ frame: ImageGenPreviewFrame) -> UIImage? {
        guard frame.bytes.count <= ceiling, let image = UIImage(data: frame.bytes) else { return nil }
        return image.preparingForDisplay() ?? image
    }
}
