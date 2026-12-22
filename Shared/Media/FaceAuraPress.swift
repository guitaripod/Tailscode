import CoreGraphics
import Foundation
import TailscodeCore

/// Paints faces' auras into pictures off the main thread, one at a time in the order asked, so a
/// dozen faces burning at once cost the interface's thread only the moment it takes to hand a
/// picture to a layer. An aura's colours are its own in every theme, so nothing it paints reads
/// the interface.
final class FaceAuraPress: Sendable {
    static let shared = FaceAuraPress()

    private let queue = DispatchQueue(label: "com.guitaripod.tailscode.face-aura", qos: .userInitiated)

    /// Where on its picture an aura is painted: the face's square, the discs cut from it and how
    /// much of the square the character fills, in a picture `size` points across at `scale`, its
    /// glow too unless the client lights that with a layer of its own.
    struct Plate: Sendable, Equatable {
        var size: CGSize
        var scale: CGFloat
        var box: CGRect
        var disc: CGRect?
        var notches: [CGRect]
        var heroShare: CGFloat
        var dark: Bool
        var glows: Bool
    }

    /// A painted aura, handed back on the main thread: its flames behind the character, and what
    /// it throws over the character, where it throws anything.
    struct Picture: @unchecked Sendable {
        let behind: CGImage?
        let front: CGImage?
        let drawing: Int
    }

    #if DEBUG
        /// Paints on the caller's thread instead, for a bench that prices the press against it.
        nonisolated(unsafe) static var inline = false
    #endif

    func paint(_ aura: FaceAura, on plate: Plate, done: @escaping @MainActor @Sendable (Picture) -> Void) {
        #if DEBUG
            if Self.inline {
                let picture = Self.picture(aura, on: plate)
                MainActor.assumeIsolated { done(picture) }
                return
            }
        #endif
        queue.async {
            let picture = Self.picture(aura, on: plate)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(picture) } }
        }
    }

    /// How many pixels a point an aura is painted at on a screen of `screen`: never more than two,
    /// which soft flames need no more than, and on a three-pixel screen less than half the pixels.
    static func scale(for screen: CGFloat) -> CGFloat { min(2, max(1, screen)) }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func picture(_ aura: FaceAura, on plate: Plate) -> Picture {
        var painter = FacePainter(
            box: plate.box, disc: plate.disc, notches: plate.notches, ink: { _ in CGColor(gray: 0, alpha: 1) },
            dark: plate.dark)
        painter.heroShare = plate.heroShare
        let burns = !aura.behind.isEmpty || (plate.glows && !aura.glows.isEmpty)
        let behind = !burns ? nil : image(size: plate.size, scale: plate.scale) {
            painter.paintAura(aura, glows: plate.glows, in: $0)
        }
        let front = aura.front.isEmpty ? nil : image(size: plate.size, scale: plate.scale) {
            painter.paintFront(aura, in: $0)
        }
        return Picture(behind: behind, front: front, drawing: aura.drawing)
    }

    /// What `paint` draws on a clear picture `size` points across at `scale`, whose first row is its
    /// top.
    static func image(size: CGSize, scale: CGFloat, _ paint: (CGContext) -> Void) -> CGImage? {
        let width = Int((size.width * scale).rounded(.up))
        let height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        paint(context)
        return context.makeImage()
    }
}
