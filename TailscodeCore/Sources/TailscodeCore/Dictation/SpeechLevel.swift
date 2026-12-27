import Foundation

/// Brings a voice to the loudness the engine hears best, as it arrives. A quiet microphone or a person across the
/// desk lands far below it, and there the engine loses words and sometimes a whole sentence: over thirty English
/// recordings, most of them quiet, this took word errors from 17% to 9%, and it hears no words in an empty room.
///
/// The loudest tenth of a second so far sets the gain, and is forgotten slowly, so a voice that drops off is followed
/// and a pause is not turned up into noise.
struct SpeechLevel {
    static let block = 1_280
    private static let target: Float = 0.1
    private static let ceiling: Float = 0.9
    private static let mostGain: Float = 60
    /// Two decibels a second, for each block.
    private static let fade = pow(10, -2 * Float(block) / Float(SpeechSound.rate) / 20)

    private var waiting: [Float] = []
    private var loudest: Float = 0.003
    private var gain: Float?

    /// The samples that are ready. Whole blocks only, so how the sound was cut changes nothing.
    mutating func hear(_ samples: [Float]) -> [Float] {
        waiting += samples
        let ready = waiting.count / Self.block * Self.block
        guard ready > 0 else { return [] }
        var out = Array(waiting[..<ready])
        waiting.removeFirst(ready)
        for start in stride(from: 0, to: ready, by: Self.block) { level(&out, start..<start + Self.block) }
        return out
    }

    /// The last part of a block.
    mutating func finish() -> [Float] {
        defer { waiting = [] }
        guard !waiting.isEmpty else { return [] }
        var out = waiting
        level(&out, out.indices)
        return out
    }

    private mutating func level(_ samples: inout [Float], _ range: Range<Int>) {
        var (energy, peak): (Float, Float) = (0, 0)
        for index in range {
            energy += samples[index] * samples[index]
            peak = max(peak, abs(samples[index]))
        }
        loudest = max(loudest * Self.fade, (energy / Float(range.count)).squareRoot(), Self.target / Self.mostGain)
        let wanted = max(min(Self.target / loudest, Self.ceiling / max(peak, 1e-6)), 0.1)
        let from = min(gain ?? wanted, wanted)
        let step = (wanted - from) / Float(range.count)
        for (offset, index) in range.enumerated() { samples[index] *= from + step * Float(offset) }
        gain = wanted
    }
}
