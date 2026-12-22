import Foundation

/// Noise and choices that come out the same every time for the same seed.
struct AuraRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func bipolar() -> Double { unit() * 2 - 1 }
    mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
}

enum AuraOsc {
    /// A sawtooth at `phase` with its jump smoothed over a sample, so its overtones do not fold back
    /// as a whistle.
    static func saw(_ phase: Double, step: Double) -> Double {
        var value = 2 * phase - 1
        if phase < step {
            let t = phase / step
            value -= t + t - t * t - 1
        } else if phase > 1 - step {
            let t = (phase - 1) / step
            value -= t * t + t + t + 1
        }
        return value
    }
}

/// A state-variable filter, stable however fast its cutoff moves.
struct AuraFilter {
    private var low = 0.0, band = 0.0
    private var tuned = (cutoff: -1.0, q: 0.0, g: 0.0, k: 0.0, a1: 0.0)

    /// The filter's coefficients are worked out again only when the cutoff has moved by more than
    /// a fifth of a percent, a step no ear hears, so a sweep costs a tangent every few dozen samples
    /// instead of one a sample.
    private mutating func retune(cutoff: Double, q: Double, rate: Double) {
        guard q != tuned.q || abs(cutoff - tuned.cutoff) > tuned.cutoff * 0.002 else { return }
        let g = tan(.pi * min(cutoff, rate * 0.45) / rate)
        let k = 1 / q
        tuned = (cutoff, q, g, k, 1 / (1 + g * (g + k)))
    }

    private mutating func step(_ input: Double, cutoff: Double, q: Double, rate: Double) -> (Double, Double, Double) {
        retune(cutoff: cutoff, q: q, rate: rate)
        let g = tuned.g, k = tuned.k, a1 = tuned.a1
        let v3 = input - low
        let v1 = a1 * band + g * a1 * v3
        let v2 = low + g * v1
        band = 2 * v1 - band
        low = 2 * v2 - low
        return (v2, v1, input - k * v1 - v2)
    }

    mutating func low(_ input: Double, cutoff: Double, q: Double, rate: Double) -> Double {
        step(input, cutoff: cutoff, q: q, rate: rate).0
    }

    mutating func band(_ input: Double, cutoff: Double, q: Double, rate: Double) -> Double {
        step(input, cutoff: cutoff, q: q, rate: rate).1
    }

    mutating func high(_ input: Double, cutoff: Double, q: Double, rate: Double) -> Double {
        step(input, cutoff: cutoff, q: q, rate: rate).2
    }
}

/// A small room: four damped combs into two allpasses, each ear's lengths set apart by `spread`
/// so the two sides ring differently. Every line lives in one flat buffer, walked by hand, since a
/// room is asked for a sample a hundred thousand times a clip.
struct AuraRoom {
    private var lines: [Float]
    private var starts: [Int] = []
    private var lengths: [Int] = []
    private var heads: [Int]
    private var stores: [Float] = [0, 0, 0, 0]

    init(rate: Double, spread: Int) {
        let scale = rate / 44_100
        let sizes = [1116, 1188, 1277, 1356, 556, 441].map { Int(Double($0 + spread) * scale) }
        var at = 0
        for size in sizes {
            starts.append(at)
            lengths.append(size)
            at += size
        }
        lines = [Float](repeating: 0, count: at)
        heads = [Int](repeating: 0, count: sizes.count)
    }

    mutating func process(_ input: Float) -> Float {
        var out: Float = 0
        lines.withUnsafeMutableBufferPointer { line in
            for comb in 0..<4 {
                let at = starts[comb] + heads[comb]
                let held = line[at]
                stores[comb] = held * 0.7 + stores[comb] * 0.3
                line[at] = input + stores[comb] * 0.78
                heads[comb] = heads[comb] + 1 == lengths[comb] ? 0 : heads[comb] + 1
                out += held
            }
            out *= 0.25
            for pass in 4..<6 {
                let at = starts[pass] + heads[pass]
                let held = line[at]
                line[at] = out + held * 0.5
                heads[pass] = heads[pass] + 1 == lengths[pass] ? 0 : heads[pass] + 1
                out = held - out
            }
        }
        return out
    }
}

extension Double {
    /// A phase that has run past a whole turn brought back into it.
    var phaseWrapped: Double { self >= 1 ? self - floor(self) : self }
}
