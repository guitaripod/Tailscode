import Foundation

/// The two channels a transformation's sound is mixed in, as long as its moment and the room's tail,
/// and the layers a style's voice builds it out of: hums and rushing air for a charge, booms, bells
/// and shards for a blow, chords and choirs to blaze in. Each writes over what is already there,
/// timed to the moment, and draws its chances from one stream, so the same calls in the same order
/// always make the same sound, sample for sample.
struct SoundMix {
    let move: PowerMoment
    let rate: Double
    var left: [Float]
    var right: [Float]
    var random: AuraRandom

    init(_ move: PowerMoment, sampleRate: Int, seed: UInt64) {
        self.move = move
        rate = Double(sampleRate)
        let count = Int(((move.duration + PowerSound.tail) * rate).rounded())
        left = [Float](repeating: 0, count: count)
        right = left
        random = AuraRandom(seed: seed)
    }

    /// How many samples a slow-moving control (a pitch, a cutoff, a level) holds before it is
    /// worked out again: a third of a millisecond, finer than any ear follows.
    static let controlEvery = 16

    private var impact: Double { move.impact }

    /// The hum and the rushing air of a gather: a stack of detuned saws from `root`, two octaves
    /// below where it ends, its filter opening to `bright` and its pitch climbing with the gather,
    /// swelling on a quickening heartbeat, ducked through the last `crush` seconds and cut just
    /// before the blow.
    mutating func hum(root: Double, bright: Double, crush: Double) {
        let end = Int(impact * rate)
        var low = 0.0, middle = 0.33, high = 0.67, subPhase = 0.0
        var filterL = AuraFilter(), filterR = AuraFilter()
        var windL = AuraFilter(), windR = AuraFilter()
        var pitch = 0.0, level = 0.0, cutoff = 0.0, rush = 0.0, centre = 0.0
        for index in 0..<min(end, left.count) {
            if index % SoundMix.controlEvery == 0 {
                let t = Double(index) / rate
                let u = t / impact
                let crushed = max(0, (t - (impact - crush)) / crush)
                pitch = root * pow(2, 2 * pow(u, 1.6)) * (1 + 0.5 * crushed * crushed)
                let beat = 0.5 + 0.5 * sin(2 * .pi * (1.2 * t + 3.4 * t * t / impact))
                let fadeIn = min(1, t / 0.08)
                let cut = t > impact - 0.014 ? 0.0 : 1.0
                let duck = pow(1 - crushed, 2)
                level = fadeIn * cut * duck * (0.12 + 0.4 * pow(u, 1.3)) * (0.7 + 0.3 * beat)
                cutoff = 120 * pow(bright / 120, pow(u, 1.2))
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

    /// A blow on the impact: a boom that drops from a punch to a sub-bass rumble over `decay` seconds
    /// with a thump over it a phone's speaker can carry, a crack of white noise and a roar closing
    /// down.
    mutating func boom(decay: Double) {
        let start = Int(impact * rate)
        let length = min(left.count - start, Int((move.duration - impact + PowerSound.tail) * rate))
        guard length > 0 else { return }
        var phase = 0.0, thumpPhase = 0.25
        var crackL = AuraFilter(), crackR = AuraFilter(), bodyL = AuraFilter(), bodyR = AuraFilter()
        let rate = self.rate
        func fall(_ seconds: Double) -> Double { exp(-1 / (seconds * rate)) }
        let drops = fall(0.05), booms = fall(decay), thumpDrops = fall(0.03), thumps = fall(0.12)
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
    }

    /// A chord struck with the blow and dying as the tier settles in: saws at each of `intervals`
    /// (semitones) over an octave above `root` through a filter that closes from `bright` as it
    /// fades, with a slow shimmer between the ears.
    mutating func chord(root: Double, _ intervals: [Double], bright: Double) {
        let start = Int(impact * rate)
        let span = move.duration - impact
        let length = left.count - start
        guard length > 0 else { return }
        for (index, interval) in intervals.enumerated() {
            let frequency = root * 2 * pow(2, interval / 12)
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
                let cutoff = 300 + bright * 0.6 * opening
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

    /// The room and the finish: the instant before the blow held silent, a short stereo reverb under
    /// everything, the clip brought to `peak` through a soft limiter, and the last instants faded so
    /// it never clicks.
    mutating func finish(peak loudest: Double) -> PowerClip {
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
        let scale = peak > 0 ? Float(loudest) / peak : 0
        let fade = Int(0.05 * rate)
        var samples = [Int16](repeating: 0, count: left.count * 2)
        for index in left.indices {
            let edge = Float(min(1, Double(left.count - index) / Double(fade)))
            let start = Float(min(1, Double(index) / 48))
            let gain = scale * edge * start
            samples[2 * index] = Int16(max(-32767, min(32767, (left[index] * gain * 32767).rounded())))
            samples[2 * index + 1] = Int16(max(-32767, min(32767, (right[index] * gain * 32767).rounded())))
        }
        return PowerClip(tier: move.tier, sampleRate: Int(rate), impact: impact, samples: samples)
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
    mutating func ping(at time: Double, pitch: Double, decay: Double, level: Double, pan: Double) {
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
    mutating func zap(at time: Double, length seconds: Double, level: Double, pan: Double) {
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

    /// The ground shaking under a gather: noise below a hundred cycles, swelling and throbbing with
    /// the shudder the box is given, or with the gather itself for a tier that has none.
    mutating func rumble() {
        let quake = move.quake
        let span = quake?.duration ?? impact
        let shakes = Double(quake?.shakes ?? 9)
        var filter = AuraFilter()
        var strength = 0.0
        for index in 0..<min(left.count, Int(span * rate)) {
            if index % SoundMix.controlEvery == 0 {
                let share = Double(index) / rate / span
                let envelope = pow(share, 0.7) * (1 - pow(share, 6))
                strength = 0.55 * envelope * (0.6 + 0.4 * abs(sin(share * shakes * .pi)))
            }
            let value = strength * filter.low(random.bipolar(), cutoff: 75, q: 1.2, rate: rate)
            left[index] += Float(value)
            right[index] += Float(value)
        }
    }

    /// A dark choir: a saw two octaves over `root` sung through the formants of an open vowel,
    /// rising from `begin` through the gather and holding through the blaze until `end`.
    mutating func choir(root: Double, from begin: Double, to end: Double) {
        var phase = 0.0
        var first = AuraFilter(), second = AuraFilter()
        let start = Int(begin * rate)
        for index in start..<min(left.count, Int(end * rate)) {
            let t = Double(index) / rate
            let rise = min(1, (t - begin) / max(0.01, impact - begin))
            let after = (t > impact ? exp(-(t - impact) / 0.6) : 1) * min(1, (end - t) / 0.2)
            let frequency = root * 4 * (1 + 0.004 * sin(2 * .pi * 5 * t))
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
    mutating func whoosh(_ edge: PowerMoment.EdgeRun) {
        let start = Int(move.edgeStart * rate)
        let length = min(left.count - start, Int(edge.run * rate))
        guard start >= 0, length > 0 else { return }
        var filterL = AuraFilter(), filterR = AuraFilter()
        var centre = 0.0, level = 0.0
        for offset in 0..<length {
            if offset % SoundMix.controlEvery == 0 {
                let share = edge.head(at: Double(offset) / rate) / edge.reach
                centre = 400 * pow(25, share)
                level = 0.45 * pow(share, 1.5)
            }
            left[start + offset] += Float(level * filterL.band(random.bipolar(), cutoff: centre, q: 2.2, rate: rate))
            right[start + offset] += Float(
                level * filterR.band(random.bipolar(), cutoff: centre * 1.05, q: 2.2, rate: rate))
        }
    }

    /// Struck metal: a bell's partials over `base`, out of tune with one another the way metal is,
    /// the high ones dying first.
    mutating func bell(_ base: Double, at time: Double) {
        let partials: [(ratio: Double, decay: Double, level: Double)] = [
            (1, 1.1, 0.1), (2.76, 0.7, 0.06), (5.4, 0.45, 0.04), (8.93, 0.28, 0.025),
        ]
        for partial in partials {
            ping(at: time, pitch: base * partial.ratio, decay: partial.decay / 4, level: partial.level, pan: 0)
        }
    }
}
