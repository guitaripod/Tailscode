import CoreImage
import TailscodeCore
import UIKit

/// What a picture leaves of itself in the room around it: its colours and none of its lines, so no word or
/// face in it is ever read through the ones on top.
struct StudioLight: Sendable {
    /// The picture a hundred pixels across and blurred there, which costs a frame nothing.
    let glow: CGImage
    /// The few colours it is remembered by.
    let colors: [PresenceRGB]

    private static let side: CGFloat = 96
    private static let blur = 14.0
    private static let grain = 12
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Reads a picture's light. Never called on the main thread, which has a frame to make.
    static func of(_ picture: CGImage) -> StudioLight {
        let whole = CIImage(cgImage: picture)
        let scale = side / max(whole.extent.width, whole.extent.height, 1)
        let small = whole.transformed(by: CGAffineTransform(scaleX: scale, y: scale), highQualityDownsample: true)
        let soft = small.clampedToExtent().applyingGaussianBlur(sigma: blur)
        let glow = context.createCGImage(soft, from: small.extent.integral) ?? picture
        return StudioLight(glow: glow, colors: PortalPalette.colors(in: pixels(of: picture)))
    }

    private static func pixels(of picture: CGImage) -> [PresenceRGB] {
        var bytes = [UInt8](repeating: 0, count: grain * grain * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { room in
            guard
                let page = CGContext(
                    data: room.baseAddress, width: grain, height: grain, bitsPerComponent: 8,
                    bytesPerRow: grain * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            page.interpolationQuality = .medium
            page.draw(picture, in: CGRect(x: 0, y: 0, width: grain, height: grain))
            return true
        }
        guard isDrawn else { return [] }
        return stride(from: 0, to: bytes.count, by: 4).map { at in
            PresenceRGB(
                red: Double(bytes[at]) / 255, green: Double(bytes[at + 1]) / 255, blue: Double(bytes[at + 2]) / 255)
        }
    }
}
