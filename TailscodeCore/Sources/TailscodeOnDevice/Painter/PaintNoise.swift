#if canImport(CoreAI)
import Accelerate
import Foundation

/// The noise `torch.randn` draws for a seed, so a seed paints here what it paints anywhere else
/// this model runs.
struct PaintNoise {
    private var key = [UInt32](repeating: 0, count: 624)
    private var position = 624

    init(seed: UInt32) {
        var value = seed
        for index in key.indices {
            key[index] = value
            value = 1_812_433_253 &* (value ^ (value >> 30)) &+ UInt32(index + 1)
        }
    }

    /// A count that is a multiple of sixteen, which every latent is.
    mutating func normals(_ count: Int) -> [Float] {
        precondition(count % 16 == 0)
        var uniform = [Double](repeating: 0, count: count)
        for index in uniform.indices { uniform[index] = Double(next() & 0xff_ffff) / 16_777_216 }
        let half = count / 2
        var radius = [Double](repeating: 0, count: half)
        var angle = [Double](repeating: 0, count: half)
        for pair in 0..<half {
            let at = pair / 8 * 16 + pair % 8
            radius[pair] = 1 - uniform[at]
            angle[pair] = 2 * .pi * uniform[at + 8]
        }
        vForce.log(radius, result: &radius)
        for pair in 0..<half { radius[pair] = (-2 * radius[pair]).squareRoot() }
        let sines = vForce.sin(angle)
        let cosines = vForce.cos(angle)
        var noise = [Float](repeating: 0, count: count)
        for pair in 0..<half {
            let at = pair / 8 * 16 + pair % 8
            noise[at] = Float(radius[pair] * cosines[pair])
            noise[at + 8] = Float(radius[pair] * sines[pair])
        }
        return noise
    }

    private mutating func next() -> UInt32 {
        if position == 624 { refill() }
        var value = key[position]
        position += 1
        value ^= value >> 11
        value ^= (value << 7) & 0x9d2c_5680
        value ^= (value << 15) & 0xefc6_0000
        return value ^ (value >> 18)
    }

    private mutating func refill() {
        for index in 0..<624 {
            let mixed = (key[index] & 0x8000_0000) | (key[(index + 1) % 624] & 0x7fff_ffff)
            key[index] = key[(index + 397) % 624] ^ (mixed >> 1) ^ (mixed & 1 == 0 ? 0 : 0x9908_b0df)
        }
        position = 0
    }
}
#endif
