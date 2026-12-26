import Dispatch
import Foundation

/// A picture on its way out of noise, which is how the model it stands for makes one: the broad shapes
/// come first, out of a mist of colour, and the detail last. `progress` is how far it has come, 0 being
/// noise alone and 1 the finished picture, and `seed` which noise it is, so a picture that is waiting
/// can stir without going anywhere.
///
/// The scene is painted once, when this is made, and each frame after that costs a few milliseconds.
/// Both are work for a queue of their own and never for the one that draws.
public struct PictureBirth: Sendable {
    private struct Level: Sendable {
        let width: Int
        let height: Int
        var pixels: [SIMD4<Float>]
    }

    private static let noiseRows = 72

    public let width: Int
    public let height: Int
    private let levels: [Level]

    public init(width: Int, height: Int) {
        self.width = max(8, width)
        self.height = max(8, height)
        levels = Self.pyramid(from: Self.painted(width: self.width, height: self.height))
    }

    /// The finished picture on its own, at whatever size it is wanted.
    public static func finished(width: Int, height: Int) -> NeuralSurface {
        surface(of: painted(width: max(8, width), height: max(8, height)))
    }

    public func frame(progress: Double, seed: UInt64) -> NeuralSurface {
        let come = Float(progress.isFinite ? min(max(progress, 0), 1) : 0)
        if come >= 1 { return Self.surface(of: levels[0]) }
        let depth = Float(levels.count - 1) * pow(1 - come, 0.85)
        let coarse = levels[min(levels.count - 1, Int(depth) + 1)]
        let fine = levels[Int(depth)]
        let between = depth - depth.rounded(.down)
        let picture = smoothRise(-0.04, 0.60, come)
        let grit = 0.30 * (1 - come) * smoothRise(1.0, 0.75, come) + 0.05 * (1 - come)
        let mist = Self.mist(columns: max(4, Self.noiseRows * width / height), rows: Self.noiseRows, seed: seed)
        var result = NeuralSurface(width: width, height: height)
        let width = self.width
        let height = self.height
        let grain = UInt32(truncatingIfNeeded: seed &* 0x9E37_79B9)
        result.bytes.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let out = buffer
            DispatchQueue.concurrentPerform(iterations: height) { y in
                let v = (Float(y) + 0.5) / Float(height)
                var at = y * width * 4
                for x in 0..<width {
                    let u = (Float(x) + 0.5) / Float(width)
                    let near = Self.sample(fine, u, v)
                    let scene = near + (Self.sample(coarse, u, v) - near) * between
                    let noise = Self.sample(mist, u, v)
                    let speck = SceneNoise.hash(Int32(x), Int32(y), grain) - 0.5
                    let color = noise * (1 - picture) + scene * picture + (noise - 0.42) * grit + speck * (0.10 * (1 - come))
                    Self.write(color, to: out, at: at)
                    at += 4
                }
            }
        }
        return result
    }

    /// The noise the picture comes out of: soft blotches of every colour, leaning a little to the
    /// violet and rose the scene will turn out to be made of.
    private static func mist(columns: Int, rows: Int, seed: UInt64) -> Level {
        var level = Level(width: columns, height: rows, pixels: [])
        level.pixels.reserveCapacity(columns * rows)
        let salt = UInt32(truncatingIfNeeded: seed ^ (seed >> 32))
        for y in 0..<Int32(rows) {
            for x in 0..<Int32(columns) {
                func draw(_ channel: UInt32) -> Float {
                    let a = SceneNoise.hash(x, y, salt &+ channel)
                    let b = SceneNoise.hash(x, y, salt &+ channel &+ 7)
                    let c = SceneNoise.value(Float(x) * 0.31, Float(y) * 0.31, salt &+ channel &+ 13)
                    return (a + b) * 0.25 + c * 0.5 - 0.5
                }
                let light = draw(101)
                level.pixels.append(
                    SIMD4(
                        0.45 + light * 0.62 + draw(211) * 0.95, 0.33 + light * 0.62 + draw(307) * 0.80,
                        0.52 + light * 0.62 + draw(401) * 0.95, 1))
            }
        }
        return level
    }

    private static func painted(width: Int, height: Int) -> Level {
        let scene = FirstLight(aspect: Float(width) / Float(height))
        let pixel = 1 / Float(height)
        var pixels = [SIMD4<Float>](repeating: SIMD4(0, 0, 0, 1), count: width * height)
        pixels.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let out = buffer
            DispatchQueue.concurrentPerform(iterations: height) { y in
                for x in 0..<width {
                    let color = scene.color(x: (Float(x) + 0.5) * pixel, y: (Float(y) + 0.5) * pixel, pixel: pixel)
                    out[y * width + x] = SIMD4(min(color.r, 1), min(color.g, 1), min(color.b, 1), 1)
                }
            }
        }
        return Level(width: width, height: height, pixels: pixels)
    }

    /// The scene at half the size again and again, down to a handful of patches of colour.
    private static func pyramid(from whole: Level) -> [Level] {
        var levels = [whole]
        while let last = levels.last, min(last.width, last.height) > 5 {
            let width = (last.width + 1) / 2
            let height = (last.height + 1) / 2
            var next = Level(width: width, height: height, pixels: [])
            next.pixels.reserveCapacity(width * height)
            for y in 0..<height {
                let top = min(y * 2, last.height - 1) * last.width
                let low = min(y * 2 + 1, last.height - 1) * last.width
                for x in 0..<width {
                    let left = min(x * 2, last.width - 1)
                    let right = min(x * 2 + 1, last.width - 1)
                    let sum = last.pixels[top + left] + last.pixels[top + right] + last.pixels[low + left] + last.pixels[low + right]
                    next.pixels.append(sum * 0.25)
                }
            }
            levels.append(next)
        }
        return levels
    }

    @inline(__always)
    private static func sample(_ level: Level, _ u: Float, _ v: Float) -> SIMD4<Float> {
        let x = min(max(u * Float(level.width) - 0.5, 0), Float(level.width - 1))
        let y = min(max(v * Float(level.height) - 0.5, 0), Float(level.height - 1))
        let left = Int(x)
        let top = Int(y)
        let right = min(left + 1, level.width - 1)
        let low = min(top + 1, level.height - 1)
        var tx = x - Float(left)
        var ty = y - Float(top)
        tx = tx * tx * (3 - 2 * tx)
        ty = ty * ty * (3 - 2 * ty)
        return level.pixels.withUnsafeBufferPointer { pixels in
            let upper = pixels[top * level.width + left] * (1 - tx) + pixels[top * level.width + right] * tx
            let lower = pixels[low * level.width + left] * (1 - tx) + pixels[low * level.width + right] * tx
            return upper * (1 - ty) + lower * ty
        }
    }

    @inline(__always)
    private static func write(_ color: SIMD4<Float>, to out: UnsafeMutableBufferPointer<UInt8>, at index: Int) {
        let level = (color.clamped(lowerBound: SIMD4(repeating: 0), upperBound: SIMD4(repeating: 1)) * 255).rounded(.toNearestOrAwayFromZero)
        out[index] = UInt8(level.z)
        out[index + 1] = UInt8(level.y)
        out[index + 2] = UInt8(level.x)
        out[index + 3] = 255
    }

    private static func surface(of level: Level) -> NeuralSurface {
        var result = NeuralSurface(width: level.width, height: level.height)
        result.bytes.withUnsafeMutableBufferPointer { out in
            for index in 0..<(level.width * level.height) { write(level.pixels[index], to: out, at: index * 4) }
        }
        return result
    }
}
