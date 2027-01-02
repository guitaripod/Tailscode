#if canImport(CoreAI)
import Accelerate
import CoreGraphics
import Foundation

/// Pictures in and out of the planes a painter works in, each value from -1 to 1.
enum PaintPixels {
    static func image(_ planes: [Float], width: Int, height: Int) -> CGImage? {
        let count = width * height
        var bytes = [UInt8](repeating: 255, count: count * 4)
        var low: Float = 0
        var high: Float = 255
        var half: Float = 127.5
        var middle: Float = 127.5
        var plane = [Float](repeating: 0, count: count)
        planes.withUnsafeBufferPointer { source in
            bytes.withUnsafeMutableBufferPointer { target in
                for channel in 0..<3 {
                    let from = source.baseAddress! + channel * count
                    vDSP_vsmsa(from, 1, &half, &middle, &plane, 1, vDSP_Length(count))
                    vDSP_vclip(plane, 1, &low, &high, &plane, 1, vDSP_Length(count))
                    vDSP_vfixru8(plane, 1, target.baseAddress! + channel, 4, vDSP_Length(count))
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// The middle of a picture, filling the size a painter reads.
    static func planes(_ image: CGImage, width: Int, height: Int) -> [Float]? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let scale = max(
            CGFloat(width) / CGFloat(image.width), CGFloat(height) / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        context.interpolationQuality = .high
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(
            image,
            in: CGRect(
                x: (CGFloat(width) - size.width) / 2, y: (CGFloat(height) - size.height) / 2,
                width: size.width, height: size.height))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let count = width * height
        var planes = [Float](repeating: 0, count: count * 3)
        var scaleDown: Float = 1 / 127.5
        var shift: Float = -1
        planes.withUnsafeMutableBufferPointer { target in
            for channel in 0..<3 {
                let to = target.baseAddress! + channel * count
                vDSP_vfltu8(bytes + channel, 4, to, 1, vDSP_Length(count))
                vDSP_vsmsa(to, 1, &scaleDown, &shift, to, 1, vDSP_Length(count))
            }
        }
        return planes
    }
}
#endif
