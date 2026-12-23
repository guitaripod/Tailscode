import Foundation

/// The one thing a person can do in a fight: call the army on. On the next beat everybody who is at work
/// strikes together, and one called on the beat takes more of the boss's patience than one beside it. It
/// says nothing about the work, it only gives what is already there one direction.
struct RaidRally: Sendable, Equatable {
    var called: Double
    /// When everybody strikes.
    var lands: Double
    /// Whether it came on the beat.
    var isOnBeat: Bool
    /// When they can be called on again.
    var rested: Double

    /// How many beats the army needs before it can be called on again.
    static let rest = 12.0
    /// How far beside a beat still counts as on it, in seconds.
    static let grace = 0.10
    /// What it takes of the boss's patience on the beat, and beside it.
    static let onBeat = 0.12, beside = 0.05
}

extension RaidBattle {
    /// Whether anybody would come if they were called on at `time`.
    func canRally(at time: Double) -> Bool {
        stage == .fighting && !isStill && time >= (rally?.rested ?? -.infinity) && heroes.contains { $0.leaving == nil && $0.stance.fights }
    }

    /// Calls the army on. False, and nothing changed, when nobody can come.
    @discardableResult
    mutating func rally(at time: Double, tempo: some RaidTempo) -> Bool {
        guard canRally(at: time) else { return false }
        let length = tempo.length(at: time), part = tempo.count(at: time) - tempo.count(at: time).rounded(.down)
        let isOnBeat = min(part, 1 - part) * length <= RaidRally.grace
        let begins = tempo.after(time, beats: 0.5 + Self.ahead / length), lands = tempo.after(begins, beats: 1)
        rally = RaidRally(called: time, lands: lands, isOnBeat: isOnBeat, rested: tempo.after(time, beats: RaidRally.rest))
        gauge = min(1, gauge + (isBroken ? 0 : (isOnBeat ? RaidRally.onBeat : RaidRally.beside)))
        hear(.buff, at: time, gain: isOnBeat ? 1 : 0.7)
        for index in heroes.indices where heroes[index].leaving == nil && heroes[index].stance.fights {
            let hero = heroes[index], seed = heroes[index].nextSeed()
            nextVolley[hero.id] = begins
            strikes.append(
                RaidStrike(
                    kind: .bolt, element: hero.element, begins: begins, lands: lands, from: hero.place + RaidPlace(0, 0.5, -0.2), to: mark(seed), tint: hero.guise.glow,
                    amount: 26 * hero.might, weight: isOnBeat ? 0.6 : 0.4, seed: seed, isGreat: isOnBeat))
        }
        hear(isOnBeat ? .hitCritical : .hitHeavy, at: lands)
        return true
    }
}
