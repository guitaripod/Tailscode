import Foundation

/// The sound of each form, made from the very timeline the face and the window play, so the blow is
/// heard on the frame it is seen. A charge hums up through the gather with the face's own heartbeat
/// in it while the air rushes in, a breath is drawn through the crush and cut to silence for an
/// instant, and then the blow: a sub-bass boom, a crack, the body's shards ringing off and the new
/// form's chord blazing out over it, ringing in a room and dying as the form settles. Every form has
/// its own voice: gold sparkles, the second crackles with lightning, the third rumbles the ground,
/// the fourth form sings in a dark choir under its streaks of metal and the blue one rings like glass.
struct FireboxVoice: PowerVoiceDesign {
    func clip(_ move: PowerMoment, sampleRate: Int) -> PowerClip {
        let form = Form.of(move.tier)
        var mix = SoundMix(move, sampleRate: sampleRate, seed: 0x5EED_0000 &+ UInt64(move.tier.rawValue))
        mix.hum(root: form.root, bright: form.bright, crush: FireboxMoment.crush)
        gather(form, into: &mix)
        mix.boom(decay: form.boomDecay)
        shatter(form, into: &mix)
        mix.chord(root: form.root, form.chord, bright: form.bright)
        return mix.finish(peak: form.peak)
    }

    /// What a form adds while it gathers: sparkles quickening, lightning crackling, the ground
    /// rumbling, a choir rising, and the metal whooshing round the window's edge to meet on the
    /// blow.
    private func gather(_ form: Form, into mix: inout SoundMix) {
        let impact = mix.move.impact, crushed = impact - FireboxMoment.crush
        if form.sparkles {
            var time = 0.05
            while time < crushed {
                let u = time / impact
                mix.ping(
                    at: time, pitch: mix.random.between(2600, 7200), decay: mix.random.between(0.03, 0.07),
                    level: 0.05 + 0.06 * u, pan: mix.random.bipolar())
                time += 1 / (4 + 26 * u * u) * mix.random.between(0.5, 1.5)
            }
        }
        if form.crackles {
            var time = 0.15
            while time < crushed {
                let u = time / impact
                mix.zap(
                    at: time, length: mix.random.between(0.025, 0.07), level: 0.05 + 0.12 * u, pan: mix.random.bipolar())
                time += 1 / (2 + 14 * u * u) * mix.random.between(0.4, 1.6)
            }
        }
        if form.rumbles { mix.rumble() }
        if form.sings { mix.choir(root: form.root, from: 0.25 * impact, to: mix.move.duration) }
        if let edge = mix.move.edge { mix.whoosh(edge) }
    }

    /// The shards ringing off in both ears, and for the last two forms the edge ringing like struck metal.
    private func shatter(_ form: Form, into mix: inout SoundMix) {
        let impact = mix.move.impact
        for _ in 0..<26 {
            let share = mix.random.unit()
            mix.ping(
                at: impact + 0.01 + 0.5 * share * share, pitch: mix.random.between(1800, 6000) * form.bright / 5200,
                decay: mix.random.between(0.03, 0.09), level: mix.random.between(0.06, 0.12), pan: mix.random.bipolar())
        }
        if let bell = form.bell { mix.bell(bell, at: impact) }
        guard mix.move.edge?.glitters == true else { return }
        for _ in 0..<14 {
            mix.ping(
                at: impact + mix.random.between(0.05, 0.7), pitch: mix.random.between(4000, 9000),
                decay: mix.random.between(0.04, 0.1), level: mix.random.between(0.03, 0.07), pan: mix.random.bipolar())
        }
    }

    /// What one form sounds like: the note its charge climbs from, the chord it blazes out in, how
    /// bright it gets, and what it adds of its own.
    private struct Form {
        let root: Double
        let chord: [Double]
        let bright: Double
        let boomDecay: Double
        let peak: Double
        var sparkles = false
        var crackles = false
        var rumbles = false
        var sings = false
        var bell: Double?

        static func of(_ tier: PowerTier) -> Form {
            switch tier {
            case .rest, .one:
                return Form(root: 55, chord: [0, 7, 12, 16, 19], bright: 5200, boomDecay: 0.45, peak: 0.8, sparkles: true)
            case .two:
                return Form(
                    root: 58.27, chord: [0, 7, 12, 16, 19], bright: 6400, boomDecay: 0.5, peak: 0.84, sparkles: true,
                    crackles: true)
            case .three:
                return Form(
                    root: 41.2, chord: [0, 7, 12, 16, 24], bright: 4200, boomDecay: 0.85, peak: 0.92, crackles: true,
                    rumbles: true)
            case .four:
                return Form(
                    root: 49, chord: [0, 7, 12, 15, 19], bright: 3600, boomDecay: 0.7, peak: 0.92, rumbles: true,
                    sings: true, bell: 660)
            case .five:
                return Form(
                    root: 61.74, chord: [0, 7, 11, 14, 19], bright: 8000, boomDecay: 0.65, peak: 0.95, sparkles: true,
                    crackles: true, bell: 1046.5)
            }
        }
    }
}
