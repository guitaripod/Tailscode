import Foundation

/// A colour as the scene mixes it: linear enough to add light to, never outside what a screen shows
/// once it is written.
struct SceneColor: Sendable {
    var r: Float
    var g: Float
    var b: Float

    init(_ r: Float, _ g: Float, _ b: Float) {
        self.r = r
        self.g = g
        self.b = b
    }

    static func + (a: SceneColor, b: SceneColor) -> SceneColor { SceneColor(a.r + b.r, a.g + b.g, a.b + b.b) }

    static func * (a: SceneColor, k: Float) -> SceneColor { SceneColor(a.r * k, a.g * k, a.b * k) }

    func mixed(_ other: SceneColor, _ t: Float) -> SceneColor {
        let k = min(max(t, 0), 1)
        return SceneColor(r + (other.r - r) * k, g + (other.g - g) * k, b + (other.b - b) * k)
    }
}

/// Smooth noise out of nothing but whole numbers, so the same scene is painted on every device.
enum SceneNoise {
    static func hash(_ x: Int32, _ y: Int32, _ seed: UInt32) -> Float {
        var h = UInt32(bitPattern: x) &* 0x9E37_79B1 ^ UInt32(bitPattern: y) &* 0x85EB_CA77 ^ seed &* 0xC2B2_AE3D
        h ^= h >> 15
        h = h &* 0x2C1B_3C6D
        h ^= h >> 12
        h = h &* 0x297A_2D39
        h ^= h >> 15
        return Float(h >> 8) / 16_777_216
    }

    static func value(_ x: Float, _ y: Float, _ seed: UInt32) -> Float {
        let fx = x.rounded(.down)
        let fy = y.rounded(.down)
        let ix = Int32(fx)
        let iy = Int32(fy)
        let tx = x - fx
        let ty = y - fy
        let sx = tx * tx * (3 - 2 * tx)
        let sy = ty * ty * (3 - 2 * ty)
        let top = hash(ix, iy, seed) + (hash(ix &+ 1, iy, seed) - hash(ix, iy, seed)) * sx
        let low = hash(ix, iy &+ 1, seed) + (hash(ix &+ 1, iy &+ 1, seed) - hash(ix, iy &+ 1, seed)) * sx
        return top + (low - top) * sy
    }

    static func layered(_ x: Float, _ y: Float, _ seed: UInt32, octaves: Int) -> Float {
        var sum: Float = 0
        var weight: Float = 0.5
        var px = x
        var py = y
        for octave in 0..<octaves {
            sum += value(px, py, seed &+ UInt32(octave) &* 57) * weight
            weight *= 0.5
            px = px * 2.03 + 11.7
            py = py * 2.03 + 4.3
        }
        return sum
    }
}

func smoothRise(_ low: Float, _ high: Float, _ x: Float) -> Float {
    let t = min(max((x - low) / (high - low), 0), 1)
    return t * t * (3 - 2 * t)
}

/// The picture the first setup paints while it waits: a lake in the mountains as the sun comes up,
/// with one lit window by the water. It is worked out from its coordinates alone, so it ships as code,
/// is the same everywhere and is sharp at any size.
///
/// Its measure is the picture's height: `y` runs from 0 at the top to 1, and `x` to the picture's width
/// in heights.
struct FirstLight: Sendable {
    private struct Ridge: Sendable {
        let seed: UInt32
        let base: Float
        let rise: Float
        let pace: Float
        let near: SceneColor
        let far: SceneColor
    }

    private struct Tree: Sendable {
        let x: Float
        let foot: Float
        let height: Float
        let seed: UInt32
    }

    private static let shore: Float = 0.655
    private let aspect: Float
    private let sun: (x: Float, y: Float)
    private let ridges: [Ridge]
    private let trees: [Tree]
    private let cabin: (x: Float, y: Float)

    init(aspect: Float) {
        self.aspect = aspect
        sun = (aspect * 0.60, 0.438)
        cabin = (aspect * 0.235, 0.668)
        ridges = [
            Ridge(seed: 11, base: 0.520, rise: 0.200, pace: 2.3, near: SceneColor(0.80, 0.53, 0.56), far: SceneColor(0.98, 0.70, 0.55)),
            Ridge(seed: 23, base: 0.570, rise: 0.190, pace: 3.1, near: SceneColor(0.52, 0.36, 0.52), far: SceneColor(0.86, 0.55, 0.53)),
            Ridge(seed: 37, base: 0.615, rise: 0.150, pace: 4.2, near: SceneColor(0.27, 0.22, 0.40), far: SceneColor(0.62, 0.40, 0.50)),
            Ridge(seed: 53, base: 0.650, rise: 0.090, pace: 6.4, near: SceneColor(0.10, 0.11, 0.23), far: SceneColor(0.34, 0.25, 0.39)),
        ]
        trees = Self.plant(aspect: aspect)
    }

    private static func plant(aspect: Float) -> [Tree] {
        var trees: [Tree] = []
        let count = Int(aspect * 46)
        for index in 0..<count {
            let at = (Float(index) + SceneNoise.hash(Int32(index), 3, 9) * 0.9) / Float(count)
            let edge = abs(at - 0.56) * 2
            guard SceneNoise.hash(Int32(index), 5, 9) < smoothRise(0.42, 0.95, edge) + 0.10 else { continue }
            let height = 0.030 + 0.115 * smoothRise(0.35, 1.05, edge) * (0.55 + 0.45 * SceneNoise.hash(Int32(index), 7, 9))
            trees.append(
                Tree(
                    x: at * aspect, foot: shore + 0.012 + 0.010 * SceneNoise.hash(Int32(index), 8, 9),
                    height: height, seed: UInt32(index)))
        }
        for index in 0..<7 {
            let left = index < 4
            let offset = Float(left ? index : index - 4)
            trees.append(
                Tree(
                    x: left ? aspect * (0.020 + 0.050 * offset) : aspect * (0.985 - 0.058 * offset),
                    foot: 0.985 + 0.02 * offset, height: (left ? 0.42 : 0.34) - 0.075 * offset
                        + 0.05 * SceneNoise.hash(Int32(index), 9, 3),
                    seed: UInt32(900 + index)))
        }
        return trees
    }

    /// The colour at a point, `pixel` being how much of the picture one pixel covers.
    func color(x: Float, y: Float, pixel: Float) -> SceneColor {
        let water = y > Self.shore
        var color = water ? lake(x: x, y: y, pixel: pixel) : land(x: x, y: y, pixel: pixel)
        color = standing(over: color, x: x, y: y, pixel: pixel)
        let dx = x / aspect - 0.5
        let dy = y - 0.5
        return color * (1 - 0.42 * smoothRise(0.30, 0.95, (dx * dx * 1.1 + dy * dy).squareRoot() * 1.25))
    }

    private func sky(x: Float, y: Float) -> SceneColor {
        let stops: [(Float, SceneColor)] = [
            (0.00, SceneColor(0.055, 0.075, 0.215)), (0.14, SceneColor(0.135, 0.130, 0.360)),
            (0.27, SceneColor(0.385, 0.225, 0.480)), (0.37, SceneColor(0.800, 0.385, 0.455)),
            (0.45, SceneColor(1.000, 0.625, 0.390)), (0.54, SceneColor(1.000, 0.835, 0.555)),
        ]
        var color = stops[stops.count - 1].1
        for index in 1..<stops.count where y < stops[index].0 {
            color = stops[index - 1].1.mixed(stops[index].1, smoothRise(stops[index - 1].0, stops[index].0, y))
            break
        }
        let dx = x - sun.x
        let dy = (y - sun.y) * 1.15
        let away = (dx * dx + dy * dy).squareRoot()
        color = color + SceneColor(1.0, 0.56, 0.26) * (0.42 * exp(-away * 5.2)) + SceneColor(1.0, 0.80, 0.52) * (0.55 * exp(-away * 17))
        let warp = SceneNoise.layered(x * 1.6, y * 5, 71, octaves: 3)
        let drift = SceneNoise.layered(x * 2.1 + warp * 1.3, y * 13 + warp * 2.6, 77, octaves: 5)
        let band = smoothRise(0.04, 0.20, y) * (1 - smoothRise(0.40, 0.50, y))
        let cloud = smoothRise(0.47, 0.72, drift) * band
        let lit = SceneColor(1.0, 0.62, 0.50).mixed(SceneColor(0.46, 0.29, 0.53), smoothRise(0.40, 0.12, y))
        color = color.mixed(lit + SceneColor(1, 0.7, 0.4) * (0.45 * exp(-away * 4)), cloud * 0.72)
        return color + stars(x: x, y: y) * (1 - cloud)
    }

    private func stars(x: Float, y: Float) -> SceneColor {
        guard y < 0.26 else { return SceneColor(0, 0, 0) }
        let grid: Float = 34
        let cx = (x * grid).rounded(.down)
        let cy = (y * grid).rounded(.down)
        let chance = SceneNoise.hash(Int32(cx), Int32(cy), 201)
        guard chance > 0.70 else { return SceneColor(0, 0, 0) }
        let px = cx + 0.2 + 0.6 * SceneNoise.hash(Int32(cx), Int32(cy), 203)
        let py = cy + 0.2 + 0.6 * SceneNoise.hash(Int32(cx), Int32(cy), 207)
        let dx = x * grid - px
        let dy = y * grid - py
        let size = 0.045 + 0.05 * (chance - 0.70) / 0.30
        let light = exp(-(dx * dx + dy * dy) / (size * size)) * smoothRise(0.27, 0.05, y)
        return SceneColor(0.95, 0.94, 1.0) * (light * 0.95)
    }

    private func crest(_ ridge: Ridge, _ x: Float) -> Float {
        let broad = SceneNoise.layered(x * ridge.pace, 0.5, ridge.seed, octaves: 2) / 0.75
        let fine = 1 - abs(2 * SceneNoise.layered(x * ridge.pace * 2.6, 3.5, ridge.seed &+ 5, octaves: 5) - 1)
        let valley = smoothRise(0.0, 0.34, abs(x / aspect - 0.60))
        return ridge.base - ridge.rise * (0.32 + 0.68 * valley) * (0.72 * broad + 0.28 * fine)
    }

    private func land(x: Float, y: Float, pixel: Float, mirrored: Bool = false) -> SceneColor {
        var color = sky(x: x, y: y)
        let dx = x - sun.x
        let dy = y - sun.y
        let reach = (dx * dx + dy * dy).squareRoot()
        let disc = mirrored ? 0.55 * exp(-reach * reach * 420) : smoothRise(0.043 + pixel, 0.043 - pixel, reach)
        color = color.mixed(SceneColor(1.0, 0.965, 0.86), disc)
        for ridge in ridges {
            let top = crest(ridge, x)
            guard y > top - pixel else { continue }
            let depth = y - top
            let slope = (crest(ridge, x + 0.022) - crest(ridge, x - 0.022)) / 0.044
            let facing = min(max(slope * (x < sun.x ? -1 : 1) * 0.9 + 0.35, 0), 1)
            let rock = SceneNoise.layered(x * 17 + y * 23, y * 31 - x * 12, ridge.seed &+ 40, octaves: 4)
            var face = ridge.near.mixed(ridge.far, smoothRise(0.0, 0.13, depth) * 0.85)
            face = face * (0.86 + 0.30 * rock)
            face = face + SceneColor(1.0, 0.60, 0.34) * (0.30 * facing * exp(-depth * 30) * exp(-reach * 1.7))
            color = color.mixed(face, smoothRise(top - pixel * 0.7, top + pixel * 0.7, y))
        }
        let mist = smoothRise(0.565, Self.shore, y) * (0.55 + 0.6 * SceneNoise.layered(x * 3.2, y * 16, 91, octaves: 4))
        return color.mixed(SceneColor(0.96, 0.66, 0.56), mist * 0.52)
    }

    private func lake(x: Float, y: Float, pixel: Float) -> SceneColor {
        let depth = (y - Self.shore) / (1 - Self.shore)
        let scale = 1 / (0.10 + depth)
        let swell = SceneNoise.layered(x * 7 * scale * 0.55, (y - Self.shore) * 150 * scale * 0.5, 131, octaves: 4) - 0.47
        let mirror = Self.shore - (y - Self.shore) * 1.02 + swell * (0.010 + 0.070 * depth)
        let shifted = x + swell * (0.006 + 0.050 * depth)
        var color = land(x: shifted, y: min(mirror, Self.shore - 0.002), pixel: pixel * 3, mirrored: true)
        color = reflectedTrees(over: color, x: shifted, y: mirror, pixel: pixel)
        color = (color * (0.90 - 0.30 * depth)).mixed(SceneColor(0.13, 0.11, 0.30), 0.10 + 0.40 * depth)
        let path = exp(-pow(abs(x - sun.x) / (0.030 + 0.13 * depth), 2))
        let sparkle = smoothRise(0.06, 0.20, swell + 0.06 * path)
        color = color + SceneColor(1.0, 0.70, 0.42) * (path * sparkle * (0.85 - 0.45 * depth))
        return color + SceneColor(1.0, 0.62, 0.45) * (0.16 * exp(-depth * 40))
    }

    private func reflectedTrees(over color: SceneColor, x: Float, y: Float, pixel: Float) -> SceneColor {
        var result = color
        for tree in trees where tree.foot < 0.75 {
            result = result.mixed(SceneColor(0.055, 0.060, 0.135), cover(tree, x: x, y: y, pixel: pixel * 3) * 0.8)
        }
        let window = SceneColor(1.0, 0.70, 0.30)
        let dx = (x - cabin.x) / 0.007
        let below = y - (cabin.y - 0.045)
        return result + window * (0.55 * exp(-dx * dx) * smoothRise(-0.10, 0.0, below) * smoothRise(0.03, 0.0, below))
    }

    private func cover(_ tree: Tree, x: Float, y: Float, pixel: Float) -> Float {
        let up = (tree.foot - y) / tree.height
        guard up > -0.02, up < 1.02 else { return 0 }
        let half = tree.height * 0.23
        let dx = x - tree.x
        guard abs(dx) < half * 1.4 else { return 0 }
        let tiers: Float = tree.height > 0.2 ? 15 : 8
        let tier = (1 - up) * tiers
        let within = tier - tier.rounded(.down)
        let ragged = SceneNoise.value(dx * 160 / max(tree.height * 4, 0.4), y * 220 / max(tree.height * 4, 0.4), tree.seed)
        let reach = half * (1 - up) * (0.58 + 0.46 * within) + half * 0.16 * (ragged - 0.5) * min(1, (1 - up) * 6)
        let spire = tree.height * 0.010 * (1.02 - up)
        return smoothRise(pixel, -pixel, abs(dx) - max(reach, spire))
    }

    /// The near bank with its trees and the cabin, over whatever is behind it.
    private func standing(over behind: SceneColor, x: Float, y: Float, pixel: Float) -> SceneColor {
        var color = behind
        let bank = Self.shore + 0.004 + 0.012 * SceneNoise.layered(x * 9, 1.5, 151, octaves: 3)
        let strip = smoothRise(Self.shore - 0.006, Self.shore - 0.006 + pixel * 2, y) * smoothRise(bank + pixel, bank - pixel, y)
        color = color.mixed(SceneColor(0.060, 0.062, 0.140), strip)
        for tree in trees where tree.foot < 0.75 {
            let ink = SceneColor(0.050, 0.055, 0.130).mixed(SceneColor(0.42, 0.24, 0.34), 0.20 * exp(-abs(tree.x - sun.x) * 5))
            color = color.mixed(ink, cover(tree, x: x, y: y, pixel: pixel) * smoothRise(bank + pixel, bank - pixel, y))
        }
        color = lodge(over: color, x: x, y: y, pixel: pixel)
        for tree in trees where tree.foot >= 0.75 {
            color = color.mixed(
                SceneColor(0.022, 0.028, 0.080).mixed(SceneColor(0.115, 0.085, 0.200), smoothRise(0.95, 0.62, y)),
                cover(tree, x: x, y: y, pixel: pixel))
        }
        let ground = 0.955 - 0.05 * smoothRise(0.30, 0.0, x / aspect) - 0.04 * smoothRise(0.70, 1.0, x / aspect)
            + 0.02 * SceneNoise.layered(x * 14, 2.5, 171, octaves: 4)
        return color.mixed(SceneColor(0.016, 0.020, 0.055), smoothRise(ground - pixel, ground + pixel, y))
    }

    private func lodge(over behind: SceneColor, x: Float, y: Float, pixel: Float) -> SceneColor {
        let dx = x - cabin.x
        let up = cabin.y - y
        guard abs(dx) < 0.09, up > -0.02, up < 0.12 else { return behind }
        func box(_ cx: Float, _ cy: Float, _ hx: Float, _ hy: Float) -> Float {
            smoothRise(pixel, -pixel, max(abs(dx - cx) - hx, abs(up - cy) - hy))
        }
        var color = behind
        color = color.mixed(SceneColor(0.085, 0.070, 0.130), box(0, 0.017, 0.030, 0.017))
        let roof = max(abs(dx) * 0.72 + (up - 0.058), 0.031 - up)
        color = color.mixed(SceneColor(0.040, 0.042, 0.100), smoothRise(pixel, -pixel, roof))
        color = color.mixed(SceneColor(0.040, 0.042, 0.100), box(0.016, 0.056, 0.0038, 0.011))
        let window = SceneColor(1.0, 0.78, 0.38)
        color = color.mixed(window, box(-0.010, 0.0185, 0.0062, 0.0068)).mixed(window, box(0.010, 0.0185, 0.0062, 0.0068))
        color = color.mixed(SceneColor(0.10, 0.07, 0.11), max(box(-0.010, 0.0185, 0.0006, 0.007), box(0.010, 0.0185, 0.0006, 0.007)))
        let glow = exp(-(dx * dx + (up - 0.018) * (up - 0.018)) * 1_500)
        return color + SceneColor(1.0, 0.55, 0.20) * (0.30 * glow)
    }
}
