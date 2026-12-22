import Foundation
import Testing

@testable import TailscodeCore

/// The transformation's sound, proved from its samples: it lasts the moment, swells through the
/// gather, falls silent for the instant before the blow, is loudest on the blow itself, never
/// clips, is the same every time and is each form's own.
@Suite struct AuraSoundTests {
    private static let tiers = PowerTier.lit

    private static func clip(_ move: PowerMoment) -> PowerClip {
        PowerStyle.superForms.voice.clip(move, sampleRate: PowerSound.sampleRate)
    }

    private static func loudness(_ clip: PowerClip, from start: Double, to end: Double) -> Double {
        let first = max(0, Int(start * Double(clip.sampleRate))), last = min(clip.frames, Int(end * Double(clip.sampleRate)))
        guard last > first else { return 0 }
        var sum = 0.0
        for frame in first..<last {
            let l = Double(clip.samples[2 * frame]) / 32767, r = Double(clip.samples[2 * frame + 1]) / 32767
            sum += (l * l + r * r) / 2
        }
        return (sum / Double(last - first)).squareRoot()
    }

    @Test("each form's sound lasts its moment and the room's tail, at the rate a speaker takes")
    func lastsTheMoment() throws {
        for tier in Self.tiers {
            let move = try #require(Power.standard.moment(from: .rest, to: tier))
            let clip = Self.clip(move)
            #expect(clip.sampleRate == 48_000)
            #expect(abs(clip.duration - (move.duration + PowerSound.tail)) < 0.001)
            #expect(clip.samples.count == clip.frames * 2)
        }
    }

    @Test("the gather swells, the instant before the blow is all but silent, and the blow is the loudest moment")
    func landsOnTheBlow() throws {
        for tier in Self.tiers {
            let move = try #require(Power.standard.moment(from: .rest, to: tier))
            let clip = Self.clip(move)
            let early = Self.loudness(clip, from: 0.15 * move.impact, to: 0.35 * move.impact)
            let late = Self.loudness(clip, from: 0.6 * move.impact, to: 0.85 * move.impact)
            #expect(late > early, "\(tier) swells through the gather")
            let held = Self.loudness(clip, from: move.impact - 0.01, to: move.impact)
            let blow = Self.loudness(clip, from: move.impact, to: move.impact + 0.06)
            #expect(blow > 4 * held, "\(tier) is cut to silence before the blow")
            let peaks = clip.peaks(Int(clip.duration * 100))
            let loudest = try #require(peaks.indices.max { peaks[$0] < peaks[$1] })
            let at = Double(loudest) / 100
            #expect(at >= move.impact - 0.02 && at < move.impact + 0.25, "\(tier) peaks on the blow, not at \(at)")
        }
    }

    @Test("no sample clips, the end fades to nothing, and the loudest form is the highest")
    func neverClips() throws {
        var peaks: [PowerTier: Double] = [:]
        for tier in Self.tiers {
            let clip = Self.clip(try #require(Power.standard.moment(from: .rest, to: tier)))
            let peak = clip.samples.map { abs(Double($0)) / 32767 }.max() ?? 0
            #expect(peak <= 0.96 && peak > 0.7)
            #expect(clip.samples.suffix(2).allSatisfy { abs($0) < 64 })
            peaks[tier] = peak
        }
        #expect((peaks[.five] ?? 0) > (peaks[.one] ?? 1))
    }

    @Test("the same transformation always sounds the same, and no two forms sound alike")
    func deterministicAndDistinct() throws {
        let move = try #require(Power.standard.moment(from: .rest, to: .four))
        #expect(Self.clip(move) == Self.clip(move))
        let clips = try Self.tiers.map { Self.clip(try #require(Power.standard.moment(from: .rest, to: $0))).samples }
        #expect(Set(clips.map { $0.hashValue }).count == Self.tiers.count)
    }

    @Test("a waveform read from the clip's kept envelope is the one read from every sample")
    func envelopePeaks() throws {
        let clip = Self.clip(try #require(Power.standard.moment(from: .rest, to: .five)))
        let columns = 128
        let exact = (0..<columns).map { column -> Double in
            let from = clip.frames * column / columns, to = clip.frames * (column + 1) / columns
            let loudest = (from..<to).map { max(abs(Int32(clip.samples[2 * $0])), abs(Int32(clip.samples[2 * $0 + 1]))) }.max() ?? 0
            return Double(loudest) / 32767
        }
        #expect(clip.peaks(columns) == exact)
        #expect(clip.peaks(4096).count == 4096)
    }

    @Test("a WAV in memory carries the clip whole behind a forty-four byte header")
    func wavHeader() throws {
        let clip = Self.clip(try #require(Power.standard.moment(from: .rest, to: .one)))
        let wav = clip.wav()
        #expect(wav.count == 44 + clip.samples.count * 2)
        #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: wav[8..<16], as: UTF8.self) == "WAVEfmt ")
        #expect(abs(clip.pcm(gain: 0.5, from: clip.duration - 0.1).count - Int(0.1 * 48_000) * 4) <= 4)
        #expect(clip.pcm(gain: 1, from: 0.7).prefix(4).allSatisfy { $0 == 0 }, "a clip joined midway eases in")
    }

    @Test("the slider's middle is a quarter of the power, its ends silence and full, and off is silent")
    func gainCurve() {
        #expect(PowerSound.gain(volume: 0) == 0)
        #expect(PowerSound.gain(volume: 1) == 1)
        #expect(abs(PowerSound.gain(volume: 0.5) - 0.25) < 1e-9)
        #expect(PowerSound.gain(volume: 2) == 1)
        #expect(Power.standard.moment(from: .rest, to: .one)?.sound == nil, "off until a person asks for it")
        #expect(Power.standard.sounded(.one).gain > 0.4, "and heard when they try it")
    }

    @Test("the bank makes a clip once, has none at rest, and lets them go when asked")
    func bank() {
        let bank = PowerSoundBank(), one = Power.standard.sounded(.one)
        #expect(bank.ready(one) == nil)
        let made = bank.clip(one)
        #expect(made != nil && bank.ready(one) == made)
        #expect(bank.ready(one.from(0.4)) == made, "where it is joined changes nothing of the clip")
        #expect(bank.clip(Power.standard.sounded(.rest)) == nil)
        bank.empty()
        #expect(bank.ready(one) == nil)
    }
}
