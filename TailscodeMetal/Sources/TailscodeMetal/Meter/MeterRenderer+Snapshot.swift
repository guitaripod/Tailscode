import CoreGraphics
import Foundation
@preconcurrency import Metal

extension MeterRenderer {
    /// One meter drawn offscreen into a picture of `width` × `height` pixels, premultiplied over
    /// transparency: for a check that reads pixels, a render tool and anything that must put a
    /// meter in an image rather than on a screen.
    public func image(of draw: MeterDraw, width: Int, height: Int) -> CGImage? {
        guard let bytes = pixels(of: draw, width: width, height: height),
            let provider = CGDataProvider(data: Data(bytes) as CFData)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// The drawn pixels, BGRA premultiplied, row by row from the top.
    public func pixels(of draw: MeterDraw, width: Int, height: Int) -> [UInt8]? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor),
            let commands = queue.makeCommandBuffer()
        else { return nil }
        encode(draw, into: texture, commandBuffer: commands)
        commands.commit()
        commands.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(
            &bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0)
        return bytes
    }
}
