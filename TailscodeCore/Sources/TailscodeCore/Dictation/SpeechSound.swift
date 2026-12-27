import Foundation

/// The microphone's 24 kHz sound as the 16 kHz the speech engine hears, a chunk at a time with nothing lost or
/// doubled where two chunks meet. Three samples become two through a windowed sinc that is closed above 8 kHz,
/// so what the lower rate cannot hold is left out rather than folded back over the voice.
struct SpeechSound {
    static let rate = 16_000
    private static let reach = 24
    private static let cutoff = 7_300.0

    /// The filter for a sample that falls on one of the input's, and for one that falls midway.
    private static let filters: [[Float]] = [0.0, 0.5].map { offset in
        let taps = (-reach + 1...reach).map { tap -> Double in
            let distance = Double(tap) - offset
            let angle = 2 * Double.pi * cutoff / 24_000 * distance
            let sinc = abs(distance) < 1e-9 ? 2 * cutoff / 24_000 : sin(angle) / (Double.pi * distance)
            let window = 0.42 + 0.5 * cos(Double.pi * distance / Double(reach)) + 0.08 * cos(2 * Double.pi * distance / Double(reach))
            return sinc * window
        }
        let sum = taps.reduce(0, +)
        return taps.map { Float($0 / sum) }
    }

    private var held = [Float](repeating: 0, count: reach - 1)
    /// Where the next sample out falls, in halves of a sample from the start of `held`.
    private var position = (reach - 1) * 2

    /// What `pcm`, 16-bit little-endian mono at 24 kHz, adds at 16 kHz.
    mutating func hear(_ pcm: Data) -> [Float] {
        pcm.withUnsafeBytes { raw in
            let input = raw.bindMemory(to: Int16.self)
            held.reserveCapacity(held.count + input.count)
            for sample in input { held.append(Float(Int16(littleEndian: sample)) / 32_768) }
        }
        return drain()
    }

    /// The last samples, which wait for sound that will not come.
    mutating func finish() -> [Float] {
        held.append(contentsOf: repeatElement(0, count: Self.reach))
        return drain()
    }

    private mutating func drain() -> [Float] {
        var out: [Float] = []
        out.reserveCapacity(held.count * 2 / 3 + 1)
        held.withUnsafeBufferPointer { held in
            while position / 2 + Self.reach < held.count {
                let first = position / 2 - Self.reach + 1
                var sum: Float = 0
                Self.filters[position % 2].withUnsafeBufferPointer { filter in
                    for index in filter.indices { sum += filter[index] * held[first + index] }
                }
                out.append(sum)
                position += 3
            }
        }
        let spent = min(position / 2 - Self.reach + 1, held.count)
        if spent > 0 {
            held.removeFirst(spent)
            position -= spent * 2
        }
        return out
    }
}
