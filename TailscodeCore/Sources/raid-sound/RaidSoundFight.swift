import TailscodeCore

/// The fight the command plays when it is given none: a stone boss met, worn down, broken, met again
/// in its last phase and beaten, every blow on the beat of the track it falls in.
enum RaidSoundFight {
    static func calls() -> [RaidSoundCall] {
        var fight = Fight()
        fight.arrive()
        fight.exchange(bars: 8, soldiers: 1)
        fight.crystal()
        fight.exchange(bars: 6, soldiers: 2)
        fight.breakDown()
        fight.lastPhase()
        fight.fall()
        return fight.calls.sorted { $0.time < $1.time }
    }

    /// The fight as it is written, bar by bar, on the measured beats of what is playing.
    private struct Fight {
        var calls: [RaidSoundCall] = []
        private var origin = 0.0
        private var piece = RaidScore.piece(.battle)
        private var bar = 0

        /// When beat `beat` of bar `bar` is heard.
        private func at(_ bar: Int, _ beat: Double = 0) -> Double {
            let index = bar * piece.beatsPerBar + Int(beat)
            let first = piece.moment(beat: index)
            return origin + first + (piece.moment(beat: index + 1) - first) * (beat - beat.rounded(.down))
        }

        private mutating func play(_ cue: RaidCue, _ time: Double, gain: Float = 1, pan: Float = 0) {
            calls.append(.play(cue, at: time, gain: gain, pan: pan, pitch: 1))
        }

        private mutating func begin(_ track: RaidTrack, at time: Double, fade: Double) {
            calls.append(.score(track, at: time, entry: .now, fade: fade, skipIntro: false))
            origin = time
            piece = RaidScore.piece(track)
            bar = 0
        }

        mutating func arrive() {
            play(.portal, 0)
            begin(.battle, at: 1.2, fade: 0.4)
            play(.bossRoar(.stone), at(2), gain: 0.9)
            play(.bossStep(.stone), at(1), pan: 0.3)
            play(.bossStep(.stone), at(1, 2), pan: 0.2)
            play(.summon, at(3), pan: -0.4)
            bar = 4
        }

        mutating func exchange(bars: Int, soldiers: Int) {
            let casts: [RaidElement] = [.fire, .ice, .thunder, .light, .dark, .wind]
            for step in 0..<bars {
                play(.swingLight, at(bar) - 0.09, pan: -0.3)
                play(.hitLight, at(bar), pan: -0.1)
                play(.hitLight, at(bar, 1.5), pan: -0.2)
                play(.swingHeavy, at(bar, 2) - 0.2, pan: -0.4)
                play(step % 4 == 3 ? .hitCritical : .hitHeavy, at(bar, 2), pan: 0)
                for soldier in 0..<soldiers { play(.volley, at(bar, 1 + Double(soldier) * 2), gain: 0.8, pan: -0.5) }
                play(.arrowLoose, at(bar, 3) - 0.12, pan: -0.7)
                play(.arrowLand, at(bar, 3), pan: 0.2)
                if step % 2 == 0 {
                    let element = casts[(bar / 2) % casts.count]
                    play(.cast(element), at(bar, 0), pan: -0.5)
                    play(.impact(element), at(bar, 3), pan: 0.15)
                }
                if step % 4 == 1 { play(.heal, at(bar, 2), gain: 0.9, pan: -0.4) }
                if step % 4 == 2 { play(.bossSlam(.stone), at(bar, 3.5)) }
                if step % 4 == 3 { play(.block, at(bar, 1), pan: -0.3) }
                bar += 1
            }
        }

        mutating func crystal() {
            play(.freeze, at(bar), pan: -0.3)
            calls.append(.muffle(1, at: at(bar), over: 0.3))
            play(.bossStep(.stone), at(bar, 2), pan: 0.2)
            play(.rallyGood, at(bar + 1), pan: 0)
            play(.rallyPerfect, at(bar + 1, 2), pan: 0)
            play(.shatter, at(bar + 2), pan: -0.3)
            calls.append(.muffle(0, at: at(bar + 2), over: 0.15))
            bar += 2
        }

        mutating func breakDown() {
            play(.bossCharge, at(bar, 2) - 2.0)
            play(.staggerBreak, at(bar, 2))
            calls.append(.duck(9, at: at(bar, 2) - 0.02, attack: 0.02, hold: 0.7, release: 1.2))
            play(.limitCharge, at(bar + 2) - 1.6)
            play(.limitRelease, at(bar + 2))
            calls.append(.duck(8, at: at(bar + 2) - 0.02, attack: 0.02, hold: 0.5, release: 1.0))
            bar += 3
        }

        mutating func lastPhase() {
            let turn = at(bar)
            play(.phaseChange, turn - 0.55)
            begin(.ascension, at: turn, fade: 0.25)
            play(.bossRoar(.stone), at(1), gain: 1)
            bar = 2
            exchange(bars: 8, soldiers: 3)
            play(.bombPlant, at(bar))
            for beat in 0..<4 { play(.bombBeep, at(bar, Double(beat))) }
            play(.bombDefused, at(bar + 1))
            bar += 1
        }

        mutating func fall() {
            play(.hitCritical, at(bar))
            play(.bossDeath, at(bar, 0.5))
            calls.append(.score(nil, at: at(bar, 1), entry: .now, fade: 2.2, skipIntro: false))
            let home = at(bar, 0.5) + 3.4
            begin(.victory, at: home, fade: 0.2)
            play(.uiAccept, home + 14)
        }
    }
}
