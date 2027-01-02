import CoreGraphics
import Foundation
import TailscodeCore

/// Lays sculpted characters into Core Graphics, for the phone's faces and icons and the Mac's alike.
extension SculptPicture {
    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// The picture as Core Graphics takes it, its first row its top.
    var image: CGImage? {
        guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: Self.space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Lays it in a context whose y runs down and whose points are `scale` pixels, pixel for pixel.
    func lay(in context: CGContext, scale: CGFloat) {
        guard let image else { return }
        context.saveGState()
        context.interpolationQuality = .none
        context.translateBy(x: CGFloat(x) / scale, y: CGFloat(y + height) / scale)
        context.scaleBy(x: 1 / scale, y: -1 / scale)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.restoreGState()
    }
}

extension CGContext {
    /// How many pixels a point of the context is across.
    var pixelsPerPoint: CGFloat { max(0.01, abs(userSpaceToDeviceSpaceTransform.a)) }

    /// Lays `pose` with the 24-unit box it stands in across `square`, and answers whether it did: a character too
    /// small to be seen as a sculpture, or never sculpted, is left to its flat shapes.
    func lay(_ pose: SculptPose, in square: CGRect, room: Double = 12, flash: FaceFlash? = nil) -> Bool {
        let scale = pixelsPerPoint
        guard
            let picture = SculptStudio.shared.picture(
                pose, unit: Double(square.width * scale / 24), x: Double(square.minX * scale), y: Double(square.minY * scale),
                room: room, flash: flash)
        else { return false }
        picture.lay(in: self, scale: scale)
        return true
    }
}

/// Calls back on the main thread each time a large page has come, for whoever draws a character once and larger
/// than its small page is.
@MainActor
final class SculptWatch {
    private nonisolated(unsafe) var token: (any NSObjectProtocol)?

    init(_ redraw: @escaping @MainActor () -> Void) {
        token = NotificationCenter.default.addObserver(forName: SculptStudio.didRead, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { redraw() }
        }
    }

    deinit { token.map { NotificationCenter.default.removeObserver($0) } }
}

extension CGColor {
    /// The colour as a GPU takes it: red, green and blue of sRGB, and how much of it there is.
    var dye: SIMD4<Float> {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let parts = converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count == 4 else {
            return SIMD4(1, 1, 1, 1)
        }
        return SIMD4(Float(parts[0]), Float(parts[1]), Float(parts[2]), Float(parts[3]))
    }
}
