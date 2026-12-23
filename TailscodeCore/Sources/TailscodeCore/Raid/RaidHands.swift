import Foundation

/// A controller in the raid, for as long as this is kept: its right stick walks round the fight, and what lands
/// there is felt through it. Everything else on it goes on working the app.
struct RaidHands: Sendable {
    struct Beat: Sendable, Equatable {
        var at: Double
        var pattern: PadRumble
        var strength: Double
    }

    let hub: PadHub
    private let claim: PadHub.Claim
    private var later: [Beat] = []
    private var last = Beat(at: -.infinity, pattern: .tick, strength: 0)

    /// How long one is felt before a weaker one may be.
    private static let rest = 0.35

    init(_ hub: PadHub) {
        self.hub = hub
        claim = hub.claim(PadButtons(), sticks: [.right])
    }

    /// Which way the view is pushed now, `-1...1` each way and up for higher.
    var push: ColosseumPoint {
        let stick = hub.latest.right
        return ColosseumPoint(x: ColosseumMath.clamp(stick.x, -1, 1), y: ColosseumMath.clamp(stick.y, -1, 1))
    }

    /// Takes in what is to be heard and answers what is to be felt at `time`: the strongest of what is due, and
    /// nothing weak right after something strong.
    mutating func feel(_ calls: [RaidSoundCall], at time: Double) -> Beat? {
        later += calls.compactMap(Self.beat)
        let due = later.filter { $0.at <= time }
        guard let most = due.max(by: { $0.strength < $1.strength }) else { return nil }
        later.removeAll { $0.at <= time }
        guard time - most.at < 0.2, time - last.at > Self.rest || most.strength > last.strength else { return nil }
        last = Beat(at: time, pattern: most.pattern, strength: most.strength)
        return last
    }

    /// How a sound is felt: what the boss does and what is done to it once in a while, never the army's every blow.
    static func beat(_ call: RaidSoundCall) -> Beat? {
        switch call {
        case .play(let cue, let at, let gain, _, _):
            switch cue {
            case .staggerBreak: return Beat(at: at, pattern: .break, strength: 1)
            case .bombBlast, .limitRelease: return Beat(at: at, pattern: .heavy, strength: 1)
            case .bossSlam: return Beat(at: at, pattern: .heavy, strength: 0.8)
            case .bossDeath: return Beat(at: at, pattern: .break, strength: 0.9)
            case .bossRoar: return Beat(at: at, pattern: .roar, strength: 0.7 * min(1, Double(gain)))
            case .hitCritical: return Beat(at: at, pattern: .blow, strength: 0.5 * min(1, Double(gain)))
            case .bossStep: return Beat(at: at, pattern: .blow, strength: 0.3 * min(1, Double(gain)))
            default: return nil
            }
        case .score(.victory, let at, _, _, _): return Beat(at: at, pattern: .victory, strength: 0.95)
        case .score, .duck, .muffle: return nil
        }
    }
}
