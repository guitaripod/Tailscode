import Foundation

/// A picture in straight (not premultiplied) RGBA, a row at a time from the top.
public struct SceneryBitmap: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    /// How much of the picture is lit at all, which is what the sky's density is held to.
    public var litShare: Double {
        guard width > 0, height > 0 else { return 0 }
        var lit = 0
        var index = 3
        while index < rgba.count {
            if rgba[index] > 24 { lit += 1 }
            index += 4
        }
        return Double(lit) / Double(width * height)
    }

    public var peakAlpha: Double {
        var peak: UInt8 = 0
        var index = 3
        while index < rgba.count {
            peak = max(peak, rgba[index])
            index += 4
        }
        return Double(peak) / 255
    }

    /// The alpha of one pixel, as a share.
    public func alpha(column: Int, row: Int) -> Double {
        guard (0..<width).contains(column), (0..<height).contains(row) else { return 0 }
        return Double(rgba[(row * width + column) * 4 + 3]) / 255
    }
}

/// SplitMix64: the same numbers on every machine, which a sky that must not move depends on.
struct SceneryGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }
}

/// A dense picture painted a pixel at a time, for the few pieces of scenery a stylesheet can only
/// lay as pictures: a moon, a glint on the horizon, a strip of cloud. Each pixel is asked for once
/// and written straight, so nothing larger than the picture is ever held.
enum SceneryShader {
    typealias Ink = (red: Double, green: Double, blue: Double)

    static func paint(
        width: Int, height: Int, pixel: (Int, Int) -> (ink: Ink, alpha: Double)
    ) -> SceneryBitmap {
        guard width > 0, height > 0 else { return SceneryBitmap(width: 0, height: 0, rgba: []) }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let painted = pixel(column, row)
                guard painted.alpha > 0.002 else { continue }
                let index = (row * width + column) * 4
                bytes[index] = byte(painted.ink.red)
                bytes[index + 1] = byte(painted.ink.green)
                bytes[index + 2] = byte(painted.ink.blue)
                bytes[index + 3] = byte(painted.alpha)
            }
        }
        return SceneryBitmap(width: width, height: height, rgba: bytes)
    }

    /// One straight colour laid over another, both with their own alpha.
    static func over(_ top: (Ink, Double), under bottom: (Ink, Double)) -> (ink: Ink, alpha: Double)
    {
        let alpha = top.1 + bottom.1 * (1 - top.1)
        guard alpha > 0 else { return (top.0, 0) }
        func channel(_ high: Double, _ low: Double) -> Double {
            (high * top.1 + low * bottom.1 * (1 - top.1)) / alpha
        }
        return (
            (channel(top.0.red, bottom.0.red), channel(top.0.green, bottom.0.green),
             channel(top.0.blue, bottom.0.blue)), alpha
        )
    }

    /// How much of a pixel at `x`, `y` points from a disc's centre the disc covers, its edge
    /// smoothed across one pixel.
    static func disc(x: Double, y: Double, radius: Double, scale: Double) -> Double {
        let distance = (x * x + y * y).squareRoot()
        return min(max((radius - distance) * scale + 0.5, 0), 1)
    }

    /// How much of a pixel at `x`, `y` points from a glint's centre its outline covers, counted
    /// on a four-by-four grid inside the pixel.
    static func coverage(of glint: Glint, x: Double, y: Double, radius: Double, scale: Double)
        -> Double
    {
        guard radius > 0 else { return 0 }
        let pixel = 1 / scale
        guard (x * x + y * y).squareRoot() <= radius * glint.extent + pixel else { return 0 }
        var hits = 0
        for row in 0..<4 {
            for column in 0..<4 {
                let sampleX = x + (Double(column) - 1.5) / 4 * pixel
                let sampleY = y + (Double(row) - 1.5) / 4 * pixel
                if glint.contains(x: sampleX / radius, y: sampleY / radius) { hits += 1 }
            }
        }
        return Double(hits) / 16
    }

    static func byte(_ value: Double) -> UInt8 {
        UInt8(min(max(value, 0), 1) * 255 + 0.5)
    }
}

/// The tile a layer's stars are lit onto. A sky is almost all dark, so only the lit pixels are
/// kept while it is being painted, as premultiplied light, wrapped at the edges; the whole tile
/// exists once, as the straight RGBA it is handed back in. Where two stars share a pixel the
/// light they add up to is kept whole and only its opacity is held to the ceiling on the way
/// out, so the pixel stays the colour of its stars rather than burning toward white.
struct SceneryCanvas {
    private struct Light {
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var alpha = 0.0
    }

    private let side: Int
    private var lit: [Int: Light] = [:]

    init(side: Int) {
        self.side = side
    }

    /// Lights one star, in the canvas's own pixels: a disc is its radius plus half a pixel of
    /// edge, any other glint is its outline sampled inside each pixel, and either spills the
    /// share of its light `halo` gives it.
    mutating func light(_ star: StarField.Star, halo: Double, glint: Glint = .disc) {
        guard let tint = Contrast.channels(star.tint), side > 0 else { return }
        let haloReach = halo > 0 ? star.radius * 3.2 : 0
        let shape = star.radius * glint.extent
        let reach = Int((max(shape + 1, haloReach)).rounded(.up))
        let centreX = Int(star.x.rounded(.down))
        let centreY = Int(star.y.rounded(.down))
        for row in (centreY - reach)...(centreY + reach) {
            for column in (centreX - reach)...(centreX + reach) {
                let dx = Double(column) + 0.5 - star.x
                let dy = Double(row) + 0.5 - star.y
                let distance = (dx * dx + dy * dy).squareRoot()
                let core =
                    glint == .disc
                    ? min(max(star.radius + 0.5 - distance, 0), 1)
                    : SceneryShader.coverage(of: glint, x: dx, y: dy, radius: star.radius, scale: 1)
                let spill =
                    halo > 0 ? halo * exp(-pow(distance / max(star.radius * 1.6, 0.5), 2)) : 0
                let alpha = star.alpha * max(core, spill)
                guard alpha > 0.004 else { continue }
                add(tint, alpha: alpha, column: wrapped(column), row: wrapped(row))
            }
        }
    }

    private func wrapped(_ value: Int) -> Int {
        ((value % side) + side) % side
    }

    private mutating func add(
        _ tint: (red: Double, green: Double, blue: Double), alpha: Double, column: Int, row: Int
    ) {
        let under = 1 - alpha
        var light = lit[row * side + column] ?? Light()
        light.red = tint.red * alpha + light.red * under
        light.green = tint.green * alpha + light.green * under
        light.blue = tint.blue * alpha + light.blue * under
        light.alpha = alpha + light.alpha * under
        lit[row * side + column] = light
    }

    var bitmap: SceneryBitmap {
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for (pixel, light) in lit where light.alpha > 0 {
            let index = pixel * 4
            bytes[index] = SceneryShader.byte(light.red / light.alpha)
            bytes[index + 1] = SceneryShader.byte(light.green / light.alpha)
            bytes[index + 2] = SceneryShader.byte(light.blue / light.alpha)
            bytes[index + 3] = SceneryShader.byte(min(light.alpha, Scenery.starAlphaCeiling))
        }
        return SceneryBitmap(width: side, height: side, rgba: bytes)
    }
}
