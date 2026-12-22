import Foundation

/// The sound of a transformation, made on the device from the very timeline the face and the
/// window play, so nothing is shipped and the blow is heard on the frame it is seen. A charge hums
/// up through the gather with the face's own heartbeat in it while the air rushes in, a breath is
/// drawn through the crush and cut to silence for an instant, and then the blow: a sub-bass boom,
/// a crack, the body's shards ringing off and the new form's chord blazing out over it, ringing in
/// a room and dying as the form settles. Every form has its own voice: gold sparkles, the second
/// crackles with lightning, the third rumbles the ground, the god form sings in a dark choir under
/// its streaks of metal and the blue one rings like glass. The same transformation always makes the
/// same sound, sample for sample.
public enum AuraSound {
    public static let sampleRate = 48_000
    /// How long the room keeps ringing after the moment is over.
    public static let tail = 0.6

    /// How loud a clip plays at `volume`, a share from the slider: squared, so the slider's middle
    /// sounds like half as loud rather than barely quieter.
    public static func gain(volume: Double) -> Double {
        let share = min(1, max(0, volume))
        return share * share
    }

    /// `move`'s sound, as long as the moment and its tail.
    public static func clip(_ move: AuraTransformation, sampleRate: Int = AuraSound.sampleRate) -> AuraSoundClip {
        var mix = AuraMix(move: move, voice: AuraVoice.of(move.form), rate: Double(sampleRate))
        mix.charge()
        mix.formCharge()
        mix.blow()
        mix.settle()
        return mix.finish()
    }
}

/// What one form sounds like: the note its charge climbs from, the chord it blazes out in, how
/// bright it gets, and what it adds of its own.
struct AuraVoice {
    let root: Double
    let chord: [Double]
    let bright: Double
    let boomDecay: Double
    let peak: Double
    let sparkles: Bool
    let crackles: Bool
    let rumbles: Bool
    let sings: Bool
    let bell: Double?

    static func of(_ form: AuraForm) -> AuraVoice {
        switch form {
        case .plain, .gold:
            return AuraVoice(
                root: 55, chord: [0, 7, 12, 16, 19], bright: 5200, boomDecay: 0.45, peak: 0.8, sparkles: true,
                crackles: false, rumbles: false, sings: false, bell: nil)
        case .charged:
            return AuraVoice(
                root: 58.27, chord: [0, 7, 12, 16, 19], bright: 6400, boomDecay: 0.5, peak: 0.84, sparkles: true,
                crackles: true, rumbles: false, sings: false, bell: nil)
        case .towering:
            return AuraVoice(
                root: 41.2, chord: [0, 7, 12, 16, 24], bright: 4200, boomDecay: 0.85, peak: 0.92, sparkles: false,
                crackles: true, rumbles: true, sings: false, bell: nil)
        case .crimson:
            return AuraVoice(
                root: 49, chord: [0, 7, 12, 15, 19], bright: 3600, boomDecay: 0.7, peak: 0.92, sparkles: false,
                crackles: false, rumbles: true, sings: true, bell: 660)
        case .azure:
            return AuraVoice(
                root: 61.74, chord: [0, 7, 11, 14, 19], bright: 8000, boomDecay: 0.65, peak: 0.95, sparkles: true,
                crackles: true, rumbles: false, sings: false, bell: 1046.5)
        }
    }
}

/// The two channels a clip is mixed in, and the layers that write into them.
struct AuraMix {
    let move: AuraTransformation
    let voice: AuraVoice
    let rate: Double
    var left: [Float]
    var right: [Float]
    var random: AuraRandom

    init(move: AuraTransformation, voice: AuraVoice, rate: Double) {
        self.move = move
        self.voice = voice
        self.rate = rate
        let count = Int(((move.duration + AuraSound.tail) * rate).rounded())
        left = [Float](repeating: 0, count: count)
        right = left
        random = AuraRandom(seed: 0x5EED_0000 &+ UInt64(move.form.rawValue))
    }

    /// How many samples a slow-moving control (a pitch, a cutoff, a level) holds before it is
    /// worked out again: a third of a millisecond, finer than any ear follows.
    static let controlEvery = 16

    private var impact: Double { move.impact }
    private var crush: Double { FaceEvolution.crush }

    /// The hum and the rushing air of the gather: a stack of detuned saws two octaves below where
    /// it ends, its filter opening and its pitch climbing with the gather, swelling on the face's
    /// heartbeat, ducked through the crush and cut just before the blow.
    mutating func charge() {
        let end = Int(impact * rate)
        var low = 0.0, middle = 0.33, high = 0.67, subPhase = 0.0
        var filterL = AuraFilter(), filterR = AuraFilter()
        var windL = AuraFilter(), windR = AuraFilter()
        var pitch = 0.0, level = 0.0, cutoff = 0.0, rush = 0.0, centre = 0.0
        for index in 0..<min(end, left.count) {
            if index % AuraMix.controlEvery == 0 {
                let t = Double(index) / rate
                let u = t / impact
                let crushed = max(0, (t - (impact - crush)) / crush)
                pitch = voice.root * pow(2, 2 * pow(u, 1.6)) * (1 + 0.5 * crushed * crushed)
                let beat = 0.5 + 0.5 * sin(2 * .pi * (1.2 * t + 3.4 * t * t / impact))
                let fadeIn = min(1, t / 0.08)
                let cut = t > impact - 0.014 ? 0.0 : 1.0
                let duck = pow(1 - crushed, 2)
                level = fadeIn * cut * duck * (0.12 + 0.4 * pow(u, 1.3)) * (0.7 + 0.3 * beat)
                cutoff = 120 * pow(voice.bright / 120, pow(u, 1.2))
                rush = fadeIn * cut * (0.04 + 0.2 * u * u) * (1 + 2.4 * crushed * crushed)
                centre = 300 * pow(30, u)
            }
            let step = pitch / rate
            let flat = AuraOsc.saw(low, step: step * 0.994)
            let unison = AuraOsc.saw(middle, step: step)
            let sharp = AuraOsc.saw(high, step: step * 1.006)
            low = (low + step * 0.994).phaseWrapped
            middle = (middle + step).phaseWrapped
            high = (high + step * 1.006).phaseWrapped
            let sub = sin(2 * .pi * subPhase)
            subPhase = (subPhase + step * 0.5).phaseWrapped
            let l = filterL.low(flat + 0.7 * unison, cutoff: cutoff, q: 1.1, rate: rate)
            let r = filterR.low(sharp + 0.7 * unison, cutoff: cutoff, q: 1.1, rate: rate)
            let windLeft = windL.band(random.bipolar(), cutoff: centre, q: 1.6, rate: rate)
            let windRight = windR.band(random.bipolar(), cutoff: centre * 1.07, q: 1.6, rate: rate)
            left[index] += Float(level * (0.5 * l + 0.45 * sub) + rush * windLeft)
            right[index] += Float(level * (0.5 * r + 0.45 * sub) + rush * windRight)
        }
    }

    /// What a form adds while it gathers: sparkles quickening, lightning crackling, the ground
    /// rumbling, a choir rising, and the god forms' metal whooshing round the edge to meet on the
    /// blow.
    mutating func formCharge() {
        if voice.sparkles {
            var time = 0.05
            while time < impact - crush {
                let u = time / impact
                ping(at: time, pitch: random.between(2600, 7200), decay: random.between(0.03, 0.07),
                    level: 0.05 + 0.06 * u, pan: random.bipolar())
                time += 1 / (4 + 26 * u * u) * random.between(0.5, 1.5)
            }
        }
        if voice.crackles {
            var time = 0.15
            while time < impact - crush {
                let u = time / impact
                zap(at: time, length: random.between(0.025, 0.07), level: 0.05 + 0.12 * u, pan: random.bipolar())
                time += 1 / (2 + 14 * u * u) * random.between(0.4, 1.6)
            }
        }
        if voice.rumbles { rumble() }
        if voice.sings { choir(from: 0.25 * impact, to: move.duration) }
        if let edge = move.edge { whoosh(edge) }
    }

    /// The blow: a boom that drops from a punch to a sub-bass rumble with a thump over it a phone's
    /// speaker can carry, a crack of white noise, the body's roar closing down, the shards ringing
    /// off in both ears, and for the god forms the edge ringing like struck metal.
    mutating func blow() {
        let start = Int(impact * rate)
        let length = min(left.count - start, Int((move.duration - impact + AuraSound.tail) * rate))
        guard length > 0 else { return }
        var phase = 0.0, thumpPhase = 0.25
        var crackL = AuraFilter(), crackR = AuraFilter(), bodyL = AuraFilter(), bodyR = AuraFilter()
        let rate = self.rate
        func fall(_ seconds: Double) -> Double { exp(-1 / (seconds * rate)) }
        let drops = fall(0.05), booms = fall(voice.boomDecay), thumpDrops = fall(0.03), thumps = fall(0.12)
        let cracks = fall(0.025), bodies = fall(0.3), closes = fall(0.25)
        var drop = 1.0, boomLevel = 0.9, thumpDrop = 1.0, thumpLevel = 0.5
        var crackLevel = 0.6, bodyLevel = 0.5, closing = 1.0
        let crackEnds = Int(0.35 * rate)
        for offset in 0..<length {
            let attack = min(1, Double(offset) / (0.002 * rate))
            phase = (phase + (36 + 110 * drop) / rate).phaseWrapped
            let boom = attack * boomLevel * tanh(1.6 * sin(2 * .pi * phase))
            thumpPhase = (thumpPhase + (55 + 45 * thumpDrop) / rate).phaseWrapped
            let thump = thumpLevel > 1e-5 ? attack * thumpLevel * tanh(2.2 * sin(2 * .pi * thumpPhase)) : 0
            let bodyCutoff = 3000 * closing + 150
            var l = bodyLevel * bodyL.low(random.bipolar(), cutoff: bodyCutoff, q: 0.8, rate: rate)
            var r = bodyLevel * bodyR.low(random.bipolar(), cutoff: bodyCutoff, q: 0.8, rate: rate)
            if offset < crackEnds {
                l += crackLevel * crackL.high(random.bipolar(), cutoff: 2000, q: 0.7, rate: rate)
                r += crackLevel * crackR.high(random.bipolar(), cutoff: 2000, q: 0.7, rate: rate)
            }
            drop *= drops
            boomLevel *= booms
            thumpDrop *= thumpDrops
            thumpLevel *= thumps
            crackLevel *= cracks
            bodyLevel *= bodies
            closing *= closes
            left[start + offset] += Float(boom + thump + l)
            right[start + offset] += Float(boom + thump + r)
        }
        for _ in 0..<26 {
            let share = random.unit()
            ping(at: impact + 0.01 + 0.5 * share * share, pitch: random.between(1800, 6000) * voice.bright / 5200,
                decay: random.between(0.03, 0.09), level: random.between(0.06, 0.12), pan: random.bipolar())
        }
        if let bell = voice.bell { ring(bell, at: impact) }
        if move.edge?.glitters == true {
            for _ in 0..<14 {
                ping(at: impact + random.between(0.05, 0.7), pitch: random.between(4000, 9000),
                    decay: random.between(0.04, 0.1), level: random.between(0.03, 0.07), pan: random.bipolar())
            }
        }
    }

    /// The new form's chord, struck with the blow and dying as the form settles: saws an octave
    /// over the root through a filter that closes as it fades, with a slow shimmer between the ears.
    mutating func settle() {
        let start = Int(impact * rate)
        let span = move.duration - impact
        let length = left.count - start
        guard length > 0 else { return }
        for (index, interval) in voice.chord.enumerated() {
            let frequency = voice.root * 2 * pow(2, interval / 12)
            var phase = Double(index) * 0.21
            var filter = AuraFilter()
            let pan = index.isMultiple(of: 2) ? -0.35 : 0.35
            let step = frequency / rate
            let dies = exp(-1 / (0.3 * span * rate)), closes = exp(-1 / (0.2 * span * rate))
            let wobble = 2 * .pi * (5.5 + Double(index) * 0.4) / rate
            let turn = (cos: cos(wobble), sin: sin(wobble))
            var swellDecay = 1.0, opening = 1.0, wave = (cos: 1.0, sin: 0.0)
            for offset in 0..<length {
                let a = Double(offset) / rate
                let swell = min(1, a / 0.012) * swellDecay
                let fadeOut = min(1, max(0, (Double(length - offset) / rate) / 0.3))
                let shimmer = 1 + 0.12 * wave.sin
                let saw = AuraOsc.saw(phase, step: step)
                phase = (phase + step).phaseWrapped
                let cutoff = 300 + voice.bright * 0.6 * opening
                swellDecay *= dies
                opening *= closes
                wave = (wave.cos * turn.cos - wave.sin * turn.sin, wave.sin * turn.cos + wave.cos * turn.sin)
                let tone = filter.low(saw, cutoff: cutoff, q: 0.9, rate: rate)
                let level = 0.034 * swell * fadeOut * shimmer * tone
                left[start + offset] += Float(level * (1 - pan))
                right[start + offset] += Float(level * (1 + pan))
            }
        }
    }

    /// The room and the finish: a short stereo reverb under everything, the clip's peak brought to
    /// the form's own loudness through a soft limiter, and the last instants faded so it never
    /// clicks.
    mutating func finish() -> AuraSoundClip {
        breathHeld()
        var roomL = AuraRoom(rate: rate, spread: 0), roomR = AuraRoom(rate: rate, spread: 23)
        for index in left.indices {
            let dry = (left[index] + right[index]) * 0.5
            left[index] += 0.24 * roomL.process(dry)
            right[index] += 0.24 * roomR.process(dry)
        }
        var peak: Float = 0
        for index in left.indices {
            left[index] = tanhf(left[index] * 1.2)
            right[index] = tanhf(right[index] * 1.2)
            peak = max(peak, abs(left[index]), abs(right[index]))
        }
        let scale = peak > 0 ? Float(voice.peak) / peak : 0
        let fade = Int(0.05 * rate)
        var samples = [Int16](repeating: 0, count: left.count * 2)
        for index in left.indices {
            let edge = Float(min(1, Double(left.count - index) / Double(fade)))
            let start = Float(min(1, Double(index) / 48))
            let gain = scale * edge * start
            samples[2 * index] = Int16(max(-32767, min(32767, (left[index] * gain * 32767).rounded())))
            samples[2 * index + 1] = Int16(max(-32767, min(32767, (right[index] * gain * 32767).rounded())))
        }
        return AuraSoundClip(form: move.form, sampleRate: Int(rate), impact: impact, samples: samples)
    }

    /// The instant before the blow held silent, everything but the room's ring cut for the last
    /// hundredths of a second, so the blow lands out of nothing.
    private mutating func breathHeld() {
        let from = impact - 0.018, to = impact
        let first = max(0, Int(from * rate)), last = min(left.count, Int(to * rate))
        guard last > first else { return }
        for index in first..<last {
            let t = Double(index) / rate
            let gate = Float(max(0, 1 - (t - from) / 0.004))
            left[index] *= gate
            right[index] *= gate
        }
    }

    /// One bright ping: a sine that rings for `decay` seconds, placed in the stereo field by `pan`.
    private mutating func ping(at time: Double, pitch: Double, decay: Double, level: Double, pan: Double) {
        let start = Int(time * rate)
        let length = min(left.count - start, Int(decay * 6 * rate))
        guard start >= 0, length > 0 else { return }
        let step = 2 * .pi * pitch / rate
        let turn = (cos: cos(step), sin: sin(step)), fall = exp(-1 / (decay * rate))
        var wave = (cos: 1.0, sin: 0.0), envelope = level
        let toLeft = 1 - 0.7 * pan, toRight = 1 + 0.7 * pan
        for offset in 0..<length {
            let value = envelope * min(1, Double(offset) / (0.001 * rate)) * wave.sin
            left[start + offset] += Float(value * toLeft)
            right[start + offset] += Float(value * toRight)
            wave = (wave.cos * turn.cos - wave.sin * turn.sin, wave.sin * turn.cos + wave.cos * turn.sin)
            envelope *= fall
        }
    }

    /// One crackle of lightning: white noise gated by a low buzz and thinned to its top, gone in
    /// a few hundredths of a second.
    private mutating func zap(at time: Double, length seconds: Double, level: Double, pan: Double) {
        let start = Int(time * rate)
        let length = min(left.count - start, Int(seconds * rate))
        guard start >= 0, length > 0 else { return }
        let buzz = random.between(60, 140)
        var filter = AuraFilter()
        for offset in 0..<length {
            let a = Double(offset) / rate
            let gate = sin(2 * .pi * buzz * a) > 0 ? 1.0 : 0.25
            let envelope = min(1, a / 0.002) * pow(1 - a / seconds, 2)
            let value = level * gate * envelope * filter.high(random.bipolar(), cutoff: 2400, q: 0.8, rate: rate)
            left[start + offset] += Float(value * (1 - 0.6 * pan))
            right[start + offset] += Float(value * (1 + 0.6 * pan))
        }
    }

    /// The ground shaking under the gather: noise below a hundred cycles, swelling and throbbing
    /// with the shudder the box is given, or with the gather itself for a form that has none.
    private mutating func rumble() {
        let quake = move.quake
        let span = quake?.duration ?? impact
        let shakes = Double(quake?.shakes ?? 9)
        var filter = AuraFilter()
        var strength = 0.0
        for index in 0..<min(left.count, Int(span * rate)) {
            if index % AuraMix.controlEvery == 0 {
                let share = Double(index) / rate / span
                let envelope = pow(share, 0.7) * (1 - pow(share, 6))
                strength = 0.55 * envelope * (0.6 + 0.4 * abs(sin(share * shakes * .pi)))
            }
            let value = strength * filter.low(random.bipolar(), cutoff: 75, q: 1.2, rate: rate)
            left[index] += Float(value)
            right[index] += Float(value)
        }
    }

    /// A dark choir under the god form: a saw an octave over the root sung through the formants of
    /// an open vowel, rising through the gather and holding through the blaze.
    private mutating func choir(from begin: Double, to end: Double) {
        var phase = 0.0
        var first = AuraFilter(), second = AuraFilter()
        let start = Int(begin * rate)
        for index in start..<min(left.count, Int(end * rate)) {
            let t = Double(index) / rate
            let rise = min(1, (t - begin) / max(0.01, impact - begin))
            let after = (t > impact ? exp(-(t - impact) / 0.6) : 1) * min(1, (end - t) / 0.2)
            let frequency = voice.root * 4 * (1 + 0.004 * sin(2 * .pi * 5 * t))
            let step = frequency / rate
            let saw = AuraOsc.saw(phase, step: step)
            phase = (phase + step).phaseWrapped
            let sung = first.band(saw, cutoff: 730, q: 6, rate: rate) + 0.7 * second.band(saw, cutoff: 1090, q: 7, rate: rate)
            let value = 0.22 * rise * rise * after * sung
            left[index] += Float(value)
            right[index] += Float(value)
        }
    }

    /// The edge run heard: two streams of air, one in each ear, rising in pitch as fast as the
    /// streaks gather speed and cut off where they meet on the blow.
    private mutating func whoosh(_ edge: AuraTransformation.EdgeRun) {
        let start = Int(move.edgeStart * rate)
        let length = min(left.count - start, Int(edge.run * rate))
        guard start >= 0, length > 0 else { return }
        var filterL = AuraFilter(), filterR = AuraFilter()
        var centre = 0.0, level = 0.0
        for offset in 0..<length {
            if offset % AuraMix.controlEvery == 0 {
                let share = edge.head(at: Double(offset) / rate) / edge.reach
                centre = 400 * pow(25, share)
                level = 0.45 * pow(share, 1.5)
            }
            left[start + offset] += Float(level * filterL.band(random.bipolar(), cutoff: centre, q: 2.2, rate: rate))
            right[start + offset] += Float(
                level * filterR.band(random.bipolar(), cutoff: centre * 1.05, q: 2.2, rate: rate))
        }
    }

    /// The edge struck where the streaks meet: a bell's partials, out of tune with one another the
    /// way metal is, the high ones dying first.
    private mutating func ring(_ base: Double, at time: Double) {
        let partials: [(ratio: Double, decay: Double, level: Double)] = [
            (1, 1.1, 0.1), (2.76, 0.7, 0.06), (5.4, 0.45, 0.04), (8.93, 0.28, 0.025),
        ]
        for partial in partials {
            ping(at: time, pitch: base * partial.ratio, decay: partial.decay / 4, level: partial.level, pan: 0)
        }
    }
}

/// A transformation's sound, rendered: interleaved 16-bit stereo, which every client can hand its
/// speaker as it is.
public struct AuraSoundClip: Sendable, Equatable {
    public let form: AuraForm
    public let sampleRate: Int
    /// When the blow lands, in seconds from the start.
    public let impact: Double
    /// Left and right in turn.
    public let samples: [Int16]
    /// The loudest sample in each of `envelopeSlices` even slices of the clip, read once when it is
    /// made, so a waveform drawn on every frame of its playhead never walks the samples again.
    private let envelope: [Int16]
    static let envelopeSlices = 1024

    public init(form: AuraForm, sampleRate: Int, impact: Double, samples: [Int16]) {
        self.form = form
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
