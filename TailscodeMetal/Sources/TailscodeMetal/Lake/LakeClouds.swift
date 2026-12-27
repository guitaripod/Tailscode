import Foundation

/// The slow clouds the weather over a lake is cut from.
enum LakeClouds {
    /// Gradient noise at three sizes on a square that repeats, stretched to fill 0...1.
    static func field(side: Int, seed: UInt64) -> [Float] {
        var sum = [Float](repeating: 0, count: side * side)
        for (cells, weight) in [(6, Float(0.6)), (12, 0.28), (24, 0.12)] {
            let slopes = slopes(cells: cells, seed: seed &* 977 &+ UInt64(cells))
            for y in 0..<side {
                for x in 0..<side {
                    let u = (Float(x) + 0.5) / Float(side) * Float(cells), v = (Float(y) + 0.5) / Float(side) * Float(cells)
                    let column = Int(u), row = Int(v), a = u - Float(column), b = v - Float(row)
                    func pull(_ dx: Int, _ dy: Int) -> Float {
                        let slope = slopes[(row + dy) % cells * cells + (column + dx) % cells]
                        return slope.x * (a - Float(dx)) + slope.y * (b - Float(dy))
                    }
                    let s = a * a * a * (a * (a * 6 - 15) + 10), t = b * b * b * (b * (b * 6 - 15) + 10)
                    let top = pull(0, 0) + (pull(1, 0) - pull(0, 0)) * s, low = pull(0, 1) + (pull(1, 1) - pull(0, 1)) * s
                    sum[y * side + x] += (top + (low - top) * t) * weight
                }
            }
        }
        let low = sum.min() ?? 0, high = sum.max() ?? 1
        return sum.map { ($0 - low) / max(high - low, .ulpOfOne) }
    }

    private static func slopes(cells: Int, seed: UInt64) -> [SIMD2<Float>] {
        var state = seed
        return (0..<(cells * cells)).map { _ in
            state = (state &+ 0x9E37_79B9_7F4A_7C15) &* 0xBF58_476D_1CE4_E5B9
            let angle = Float((state ^ (state >> 31)) >> 40) / Float(1 << 24) * 2 * .pi
            return SIMD2(cos(angle), sin(angle))
        }
    }
}
