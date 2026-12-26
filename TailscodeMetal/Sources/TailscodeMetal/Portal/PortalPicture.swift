import CoreGraphics
@preconcurrency import Metal

/// A picture on the GPU, ready to come out of a portal. It is put there by whichever thread makes it, which
/// should be none that draws.
public struct PortalPicture: @unchecked Sendable {
    let texture: MTLTexture
    public let width: Int
    public let height: Int

    /// `image` no larger than `side` along its longer edge, with smaller copies of itself where it `shrinks`:
    /// a finished picture is drawn at a fraction of its size and would glitter without them.
    public init?(_ image: CGImage, side: Int, shrinks: Bool = false) {
        guard let shared = PortalKit.shared else { return nil }
        self.init(image, side: side, shrinks: shrinks, on: shared)
    }

    init?(_ image: CGImage, side: Int, shrinks: Bool, on kit: PortalKit) {
        let scale = min(1, Double(side) / Double(max(image.width, image.height, 1)))
        let width = max(1, Int((Double(image.width) * scale).rounded())), height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.interpolationQuality = scale < 1 ? .medium : .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: shrinks)
        descriptor.usage = .shaderRead
        guard let bytes = context.data, let texture = kit.device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
        if shrinks, let commands = kit.queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commands.commit()
        }
        self.texture = texture
        self.width = width
        self.height = height
    }
}
