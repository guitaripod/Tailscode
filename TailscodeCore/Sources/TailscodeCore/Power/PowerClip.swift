import Foundation

/// What every transformation's sound shares, whoever's voice it is: how finely it is made, how long
/// the room rings after the moment is over, and how loud a share of the slider is.
public enum PowerSound {
    public static let sampleRate = 48_000
    /// How long the room keeps ringing after the moment is over.
    public static let tail = 0.6

    /// How loud a clip plays at `volume`, a share from the slider: squared, so the slider's middle
    /// sounds like half as loud rather than barely quieter.
    public static func gain(volume: Double) -> Double {
        let share = min(1, max(0, volume))
        return share * share
    }
}

/// A transformation's sound, rendered: interleaved 16-bit stereo, which every client can hand its
/// speaker as it is.
public struct PowerClip: Sendable, Equatable {
    public let tier: PowerTier
    public let sampleRate: Int
    /// When the blow lands, in seconds from the start.
    public let impact: Double
    /// Left and right in turn.
    public let samples: [Int16]
    /// The loudest sample in each of `envelopeSlices` even slices of the clip, read once when it is
    /// made, so a waveform drawn on every frame of its playhead never walks the samples again.
    private let envelope: [Int16]
    static let envelopeSlices = 1024

    public init(tier: PowerTier, sampleRate: Int, impact: Double, samples: [Int16]) {
        self.tier = tier
        self.sampleRate = sampleRate
        self.impact = impact
        self.samples = samples
        envelope = Self.loudest(samples, columns: Self.envelopeSlices)
    }

    public var frames: Int { samples.count / 2 }
    public var duration: Double { Double(frames) / Double(sampleRate) }

    /// Where an audition at the slider starts: a beat before the blow, so the loudness is judged on
    /// the moment that matters.
    public var blowStart: Double { max(0, impact - 0.35) }

    /// The samples from `start` seconds on at `gain`, little endian, as a speaker that takes raw
    /// PCM wants them, eased in over a hundredth of a second when they start inside the clip so the
    /// cut never clicks.
    public func pcm(gain: Double, from start: Double = 0) -> Data {
        let first = min(frames, max(0, Int(start * Double(sampleRate)))) * 2
        let scale = min(1, max(0, gain))
        let ease = first > 0 ? Double(sampleRate / 100) : 0
        var data = Data(count: (samples.count - first) * 2)
        data.withUnsafeMutableBytes { raw in
            let out = raw.bindMemory(to: Int16.self)
            for index in first..<samples.count {
                let eased = ease > 0 ? min(1, Double((index - first) / 2) / ease) : 1
                out[index - first] = Int16((Double(samples[index]) * scale * eased).rounded()).littleEndian
            }
        }
        return data
    }

    /// The whole clip as a WAV file held in memory, for a player that opens files.
    public func wav() -> Data {
        var data = Data()
        func append<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(2))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 4))
        append(UInt16(4))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(bytes)
        data.append(pcm(gain: 1))
        return data
    }

    /// How loud the clip is across `columns` slices of its length, each from 0 to 1, for drawing
    /// it.
    public func peaks(_ columns: Int) -> [Double] {
        guard columns > 0, frames > 0 else { return [] }
        guard columns <= envelope.count, envelope.count < frames else {
            return Self.loudest(samples, columns: columns).map { Double($0) / 32767 }
        }
        return (0..<columns).map { column in
            let from = envelope.count * column / columns
            let to = max(from + 1, envelope.count * (column + 1) / columns)
            return Double(envelope[from..<min(to, envelope.count)].max() ?? 0) / 32767
        }
    }

    /// The loudest of either channel in each of `columns` even slices of interleaved `samples`.
    private static func loudest(_ samples: [Int16], columns: Int) -> [Int16] {
        let frames = samples.count / 2
        guard columns > 0, frames > 0 else { return [] }
        return samples.withUnsafeBufferPointer { buffer in
            (0..<columns).map { column in
                let from = frames * column / columns, to = max(from + 1, frames * (column + 1) / columns)
                var loudest: Int32 = 0
                for frame in from..<min(to, frames) {
                    loudest = max(loudest, abs(Int32(buffer[2 * frame])), abs(Int32(buffer[2 * frame + 1])))
                }
                return Int16(min(32767, loudest))
            }
        }
    }
}
