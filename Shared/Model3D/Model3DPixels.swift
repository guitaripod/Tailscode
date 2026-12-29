import Accelerate
import CoreGraphics
import Foundation
import ImageIO

/// A model's picture as the numbers in its file: straight red, green, blue and cover, four bytes a
/// pixel. A bitmap context would multiply the cover in and a colour match would move the numbers,
/// and a surface's roughness is a number, not a colour.
struct Model3DPixels: Sendable {
    let width: Int
    let height: Int
    let bytes: Data

    /// One no side of which is longer than `widest`, or nil for bytes that are no picture.
    init?(_ data: Data, widest: Int) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let plain = Self.plain(image)
        else { return nil }
        guard let space = CGColorSpace(name: CGColorSpace.linearSRGB),
            let format = vImage_CGImageFormat(
                bitsPerComponent: 8, bitsPerPixel: 32, colorSpace: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)),
            var whole = try? vImage_Buffer(cgImage: plain, format: format)
        else { return nil }
        defer { whole.free() }
        let share = min(1, Double(widest) / Double(max(whole.width, whole.height)))
        let (width, height) = (max(1, Int(Double(whole.width) * share)), max(1, Int(Double(whole.height) * share)))
        var bytes = Data(count: width * height * 4)
        let isDone = bytes.withUnsafeMutableBytes { into in
            var target = vImage_Buffer(
                data: into.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
            return share < 1
                ? vImageScale_ARGB8888(&whole, &target, nil, vImage_Flags(kvImageHighQualityResampling)) == kvImageNoError
                : vImageCopyBuffer(&whole, &target, 4, vImage_Flags(kvImageNoFlags)) == kvImageNoError
        }
        guard isDone else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// The picture said to be in the plain space it is about to be read in, so its numbers stay.
    private static func plain(_ image: CGImage) -> CGImage? {
        let name = image.colorSpace?.model == .monochrome ? CGColorSpace.linearGray : CGColorSpace.linearSRGB
        guard image.colorSpace?.model != .indexed, let space = CGColorSpace(name: name) else { return image }
        return image.copy(colorSpace: space) ?? image
    }
}
