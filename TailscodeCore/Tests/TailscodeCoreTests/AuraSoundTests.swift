import Foundation
import Testing

@testable import TailscodeCore

/// The transformation's sound, proved from its samples: it lasts the moment, swells through the
/// gather, falls silent for the instant before the blow, is loudest on the blow itself, never
/// clips, is the same every time and is each form's own.
@Suite struct AuraSoundTests {
    private static let forms: [AuraForm] = [.gold, .charged, .towering, .crimson, .azure]

    private static func loudness(_ clip: AuraSoundClip, from start: Double, to end: Double) -> Double {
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
        for form in Self.forms {
            let move = try #require(AuraTransformation.of(form))
            let clip = AuraSound.clip(move)
            #expect(clip.sampleRate == 48_000)
            #expect(abs(clip.duration - (move.duration + AuraSound.tail)) < 0.001)
            #expect(clip.samples.count == clip.frames * 2)
        }
    }

    @Test("the gather swells, the instant before the blow is all but silent, and the blow is the loudest moment")
    func landsOnTheBlow() throws {
        for form in Self.forms {
            let move = try #require(AuraTransformation.of(form))
            let clip = AuraSound.clip(move)
            let early = Self.loudness(clip, from: 0.15 * move.impact, to: 0.35 * move.impact)
            let late = Self.loudness(clip, from: 0.6 * move.impact, to: 0.85 * move.impact)
            #expect(late > early, "\(form) swells through the gather")
            let held = Self.loudness(clip, from: move.impact - 0.01, to: move.impact)
            let blow = Self.loudness(clip, from: move.impact, to: move.impact + 0.06)
            #expect(blow > 4 * held, "\(form) is cut to silence before the blow")
            let peaks = clip.peaks(Int(clip.duration * 100))
            let loudest = try #require(peaks.indices.max { peaks[$0] < peaks[$1] })
            let at = Double(loudest) / 100
            #expect(at >= move.impact - 0.02 && at < move.impact + 0.25, "\(form) peaks on the blow, not at \(at)")
        }
    }

    @Test("no sample clips, the end fades to nothing, and the loudest form is the highest")
    func neverClips() throws {
        var peaks: [AuraForm: Double] = [:]
        for form in Self.forms {
            let clip = AuraSound.clip(try #require(AuraTransformation.of(form)))
            let peak = clip.samples.map { abs(Double($0)) / 32767 }.max() ?? 0
            #expect(peak <= 0.96 && peak > 0.7)
            #expect(clip.samples.suffix(2).allSatisfy { abs($0) < 64 })
            peaks[form] = peak
        }
        #expect((peaks[.azure] ?? 0) > (peaks[.gold] ?? 1))
    }

    @Test("the same transformation always sounds the same, and no two forms sound alike")
    func deterministicAndDistinct() throws {
        let move = try #require(AuraTransformation.of(.crimson))
        #expect(AuraSound.clip(move) == AuraSound.clip(move))
        let clips = try Self.forms.map { AuraSound.clip(try #require(AuraTransformation.of($0))).samples }
        #expect(Set(clips.map { $0.hashValue }).count == Self.forms.count)
    }

    @Test("a waveform read from the clip's kept envelope is the one read from every sample")
    func envelopePeaks() throws {
        let clip = AuraSound.clip(try #require(AuraTransformation.of(.azure)))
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
        let clip = AuraSound.clip(try #require(AuraTransformation.of(.gold)))
        let wav = clip.wav()
        #expect(wav.count == 44 + clip.samples.count * 2)
        #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: wav[8..<16], as: UTF8.self) == "WAVEfmt ")
        #expect(abs(clip.pcm(gain: 0.5, from: clip.duration - 0.1).count - Int(0.1 * 48_000) * 4) <= 4)
        #expect(clip.pcm(gain: 1, from: 0.7).prefix(4).allSatisfy { $0 == 0 }, "a clip joined midway eases in")
    }

    @Test("the slider's middle is a quarter of the power, its ends silence and full, and off is silent")
    func gainCurve() {
        #expect(AuraSound.gain(volume: 0) == 0)
        #expect(AuraSound.gain(volume: 1) == 1)
        #expect(abs(AuraSound.gain(volume: 0.5) - 0.25) < 1e-9)
        #expect(AuraSound.gain(volume: 2) == 1)
        #expect(AuraSoundSetting.standard.gain == 0)
        #expect(AuraSoundSetting(enabled: true, volume: 0.7).gain > 0.4)
    }

    @Test("the bank makes a clip once, has none for the plain form, and lets them go when asked")
    func bank() {
        let bank = AuraSoundBank()
        #expect(bank.ready(.gold) == nil)
        let made = bank.clip(.gold)
        #expect(made != nil && bank.ready(.gold) == made)
        #expect(bank.clip(.plain) == nil)
        bank.empty()
        #expect(bank.ready(.gold) == nil)
    }
}
