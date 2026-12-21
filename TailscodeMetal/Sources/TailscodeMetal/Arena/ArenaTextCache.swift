import CoreGraphics
import CoreText
import Foundation
@preconcurrency import Metal

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The words the arena says, each set once in the system's rounded face into a one-channel texture
/// and kept while it is used. A size is set at the next step of a ladder up from it and drawn
/// smaller, so a slam that pops from big to its size reuses one texture. At most `cap` are kept,
/// the least recently drawn going first; they live in memory only and go with the renderer.
final class ArenaTextCache: @unchecked Sendable {
    struct Glyphs {
        let texture: MTLTexture
        let width: Int
        let height: Int
        /// The drawn size over the size the texture was set at.
        var scale: Float
    }

    static let cap = 96

    private let device: MTLDevice
    private var entries: [String: (glyphs: Glyphs, used: UInt64)] = [:]
    private var clock: UInt64 = 0

    init(device: MTLDevice) { self.device = device }

    func texture(_ text: String, heavy: Bool, size: Double) -> Glyphs? {
        guard !text.isEmpty, size >= 1 else { return nil }
        let step = Self.step(for: size)
        let key = "\(heavy ? "h" : "r")\(step)|\(text)"
        clock &+= 1
        if var entry = entries[key] {
            entry.used = clock
            entries[key] = entry
            var glyphs = entry.glyphs
            glyphs.scale = Float(size / step)
            return glyphs
        }
        guard var glyphs = set(text, heavy: heavy, size: step) else { return nil }
        if entries.count >= Self.cap, let oldest = entries.min(by: { $0.value.used < $1.value.used })?.key {
            entries[oldest] = nil
        }
        entries[key] = (glyphs, clock)
        glyphs.scale = Float(size / step)
        return glyphs
    }

    /// The ladder's step at or above `size`: a quarter again each rung, from 10 pixels.
    static func step(for size: Double) -> Double {
        var step = 10.0
        while step < size, step < 512 { step = (step * 1.25).rounded() }
        return step
    }

    private func set(_ text: String, heavy: Bool, size: Double) -> Glyphs? {
        let font = Self.font(size: size, heavy: heavy)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let advance = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        let pad = Int(ceil(size * 0.12)) + 2
        let width = Int(ceil(advance)) + pad * 2
        let height = Int(ceil(ascent + descent)) + pad * 2
        guard width > 0, height > 0, width <= 4096, height <= 4096 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.setShouldSmoothFonts(false)
            context.textPosition = CGPoint(x: CGFloat(pad), y: CGFloat(pad) + descent)
            CTLineDraw(line, context)
            return true
        }
        guard drawn else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width)
        return Glyphs(texture: texture, width: width, height: height, scale: 1)
    }

    private static func font(size: Double, heavy: Bool) -> CTFont {
        #if os(macOS)
        let base = NSFont.systemFont(ofSize: size, weight: heavy ? .black : .bold)
        let rounded = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        return rounded as CTFont
        #else
        let base = UIFont.systemFont(ofSize: size, weight: heavy ? .black : .bold)
        let rounded = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
        return rounded as CTFont
        #endif
    }
}
