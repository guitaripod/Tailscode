import Accelerate
import TailscodeCore
import UIKit

/// The sky behind a conversation as glass shows it: blurred and toned once, away from the main
/// thread, and kept, so every card over it is a window onto the same picture instead of a blur of
/// its own.
///
/// The picture is half the sky's size, since nothing in it is sharper than the material's tightest
/// blur. A handful are kept for the life of the process, a screen's worth for each way a window has
/// lately been, and the system takes them back when it needs the room.
@MainActor
enum SkyFrost {
    struct Subject: Hashable, Sendable {
        let themeID: String
        let isDark: Bool
        let width: Int
        let height: Int
    }

    private final class Kept: NSObject {
        let subject: Subject
        init(_ subject: Subject) { self.subject = subject }
        override var hash: Int { subject.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? Kept)?.subject == subject }
    }

    private static let pictures: NSCache<Kept, CGImage> = {
        let cache = NSCache<Kept, CGImage>()
        cache.countLimit = 6
        return cache
    }()

    static func kept(_ subject: Subject) -> CGImage? { pictures.object(forKey: Kept(subject)) }

    /// The picture for a sky, made if there is none.
    static func picture(
        of subject: Subject, scenery: Scenery, canvas: String
    ) async -> CGImage? {
        if let kept = kept(subject) { return kept }
        let tone = GlassTone.regular(dark: subject.isDark)
        let size = CGSize(width: subject.width, height: subject.height)
        let made = await Task.detached(priority: .userInitiated) {
            SkyFrostPainter.paint(scenery, canvas: canvas, size: size, tone: tone)
        }.value
        if let made { pictures.setObject(made, forKey: Kept(subject)) }
        return made
    }
}

/// The arithmetic behind `SkyFrost`: the sky drawn small, each of its colours blurred twice, the two
/// blurs mixed and toned as the material does, and the answer said in the display's own wide gamut.
enum SkyFrostPainter {
    static let scale: CGFloat = 0.5
    /// Where a colour's channels lie in a pixel, in the order the display takes them.
    private static let blueByte = 0
    private static let greenByte = 1
    private static let redByte = 2

    static func paint(
        _ scenery: Scenery, canvas: String, size: CGSize, tone: GlassTone
    ) -> CGImage? {
        let width = Int((size.width * scale).rounded(.up))
        let height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / size.width, y: -CGFloat(height) / size.height)
        SceneryPainter.drawSky(scenery, canvas: canvas, in: context, sky: CGRect(origin: .zero, size: size))
        guard let data = context.data else { return nil }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let count = width * height
        let planes = [redByte, greenByte, blueByte].map { channel -> [Float] in
            var plane = [Float](repeating: 0, count: count)
            vDSP_vfltu8(bytes + channel, 4, &plane, 1, vDSP_Length(count))
            return spread(plane, width: width, height: height, tone: tone)
        }
        write(widened(toned(planes, by: tone)), into: bytes, width: width, height: height)
        return CGColorSpace(name: CGColorSpace.displayP3).flatMap { context.makeImage()?.copy(colorSpace: $0) }
    }

    private static func spread(
        _ plane: [Float], width: Int, height: Int, tone: GlassTone
    ) -> [Float] {
        let wide = blur(plane, width: width, height: height, radius: tone.wideRadius * Float(scale))
        guard tone.tightShare > 0 else { return wide }
        let tight = blur(plane, width: width, height: height, radius: tone.tightRadius * Float(scale))
        var share = tone.tightShare
        var mixed = [Float](repeating: 0, count: plane.count)
        vDSP_vintb(wide, 1, tight, 1, &share, &mixed, 1, vDSP_Length(plane.count))
        return mixed
    }

    /// Every colour as the glass shows it, in sRGB's own numbers but not held to what sRGB can show.
    private static func toned(_ planes: [[Float]], by tone: GlassTone) -> [[Float]] {
        let count = planes[0].count
        let lightness = zip(zip(planes[0], planes[1]), planes[2]).map {
            GlassTone.lightness(red: $0.0, green: $0.1, blue: $1)
        }
        return planes.map { plane in
            (0..<count).map { tone.level(plane[$0], lightness: lightness[$0]) }
        }
    }

    /// The same colours in Display P3. Light glass over a pink or a yellow ground is redder than sRGB
    /// can say, and every screen this runs on shows it.
    private static func widened(_ planes: [[Float]]) -> [[Float]] {
        let light = planes.map { plane in
            raised(vDSP.add(multiplication: (plane, 1 / (255 * 1.055)), 0.055 / 1.055), to: 2.4)
        }
        return displayP3.map { shares in
            let mixed = zip(light, shares).reduce([Float](repeating: 0, count: light[0].count)) {
                vDSP.add(multiplication: ($1.0, $1.1), $0)
            }
            return vDSP.add(multiplication: (raised(mixed, to: 1 / 2.4), 255 * 1.055), -255 * 0.055)
        }
    }

    /// Each of Display P3's primaries as shares of sRGB's.
    private static let displayP3: [[Float]] = [
        [0.82246, 0.17754, 0], [0.03319, 0.96681, 0], [0.01708, 0.0724, 0.91052],
    ]

    private static func raised(_ plane: [Float], to exponent: Float) -> [Float] {
        vForce.pow(
            bases: vDSP.threshold(plane, to: 0, with: .clampToThreshold),
            exponents: [Float](repeating: exponent, count: plane.count))
    }

    /// Writes the levels, each nudged by less than half a level in a fixed pattern, so a wash that
    /// crosses a whole screen in a dozen levels has no edges between them.
    private static func write(
        _ planes: [[Float]], into bytes: UnsafeMutablePointer<UInt8>, width: Int, height: Int
    ) {
        for (plane, byte) in zip(planes, [redByte, greenByte, blueByte]) {
            plane.withUnsafeBufferPointer { levels in
                for y in 0..<height {
                    for x in 0..<width {
                        let nudged = levels[y * width + x] + nudges[(y & 3) * 4 + (x & 3)]
                        bytes[(y * width + x) * 4 + byte] = UInt8(min(255, max(0, nudged)))
                    }
                }
            }
        }
    }

    private static let nudges: [Float] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map {
        (Float($0) + 0.5) / 16
    }

    /// A Gaussian blur along the rows and then along the columns, the edge pixels carried on past
    /// the edge.
    static func blur(_ plane: [Float], width: Int, height: Int, radius: Float) -> [Float] {
        let weights = gaussian(radius)
        let across = blurRows(plane, width: width, height: height, weights: weights)
        let turned = transposed(across, width: width, height: height)
        let down = blurRows(turned, width: height, height: width, weights: weights)
        return transposed(down, width: height, height: width)
    }

    private static func gaussian(_ radius: Float) -> [Float] {
        let reach = Int((radius * 3).rounded(.up))
        let raw = (-reach...reach).map { exp(-Float($0 * $0) / (2 * radius * radius)) }
        let whole = raw.reduce(0, +)
        return raw.map { $0 / whole }
    }

    private static func blurRows(
        _ plane: [Float], width: Int, height: Int, weights: [Float]
    ) -> [Float] {
        let reach = weights.count / 2
        var blurred = [Float](repeating: 0, count: plane.count)
        var row = [Float](repeating: 0, count: width + reach * 2)
        plane.withUnsafeBufferPointer { source in
            blurred.withUnsafeMutableBufferPointer { target in
                guard let from = source.baseAddress, let to = target.baseAddress else { return }
                for y in 0..<height {
                    let line = from + y * width
                    var first = line[0]
                    var last = line[width - 1]
                    row.withUnsafeMutableBufferPointer { padded in
                        guard let start = padded.baseAddress else { return }
                        vDSP_vfill(&first, start, 1, vDSP_Length(reach))
                        (start + reach).update(from: line, count: width)
                        vDSP_vfill(&last, start + reach + width, 1, vDSP_Length(reach))
                        vDSP_conv(
                            start, 1, weights, 1, to + y * width, 1, vDSP_Length(width),
                            vDSP_Length(weights.count))
                    }
                }
            }
        }
        return blurred
    }

    private static func transposed(_ plane: [Float], width: Int, height: Int) -> [Float] {
        var turned = [Float](repeating: 0, count: plane.count)
        vDSP_mtrans(plane, 1, &turned, 1, vDSP_Length(width), vDSP_Length(height))
        return turned
    }
}
