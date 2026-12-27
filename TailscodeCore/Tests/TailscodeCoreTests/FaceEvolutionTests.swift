import Foundation
import Testing

@testable import TailscodeCore

/// The face's transformation, proved from the frames a client draws: it plays only for a climb the
/// face sees, gathers and lands on the transformation's own blow, keeps its light in the room a
/// face has, and is gone when the moment is.
@Suite struct FaceEvolutionTests {
    private static func crest(_ tier: PowerTier) -> AgentCrest {
        AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, tier: tier)
    }

    /// A face that has worn `from` for a moment and climbs to `to` at `start`.
    private static func climbing(from: PowerTier, to: PowerTier, at start: Double = 10) -> FaceMotion {
        var motion = FaceMotion(seed: "evolution", area: .send)
        _ = motion.frame(at: start - 0.5, pose: .working, crest: crest(from), dark: true)
        _ = motion.frame(at: start - 0.02, pose: .working, crest: crest(from), dark: true)
        _ = motion.frame(at: start, pose: .working, crest: crest(to), dark: true)
        return motion
    }

    private static func frame(
        _ motion: inout FaceMotion, at time: Double, _ tier: PowerTier, dark: Bool = true
    ) -> FaceFrame {
        motion.frame(at: time, pose: .working, crest: crest(tier), dark: dark)
    }

    @Test("a face not lifted out takes a climb's fire without a show, and one long undrawn just wears it")
    func onlyTheLiftedFaceTransforms() {
        var row = FaceMotion(seed: "row")
        _ = Self.frame(&row, at: 10, .one)
        _ = Self.frame(&row, at: 10.05, .one)
        var time = 10.1
        var frames: [FaceFrame] = []
        while time < 13 {
            frames.append(Self.frame(&row, at: time, .five))
            time += 1.0 / 30
        }
        #expect(frames.allSatisfy { !$0.evolving && $0.burst.isEmpty && $0.flash == nil })
        var away = FaceMotion(seed: "away")
        _ = Self.frame(&away, at: 10, .one)
        let back = Self.frame(&away, at: 40, .five)
        var settled = FaceMotion(seed: "away")
        _ = Self.frame(&settled, at: 10, .five)
        let worn = Self.frame(&settled, at: 40, .five)
        #expect(back.aura == worn.aura, "a face back on screen wears the new form at once")
    }

    @Test("a face told of a climb while it is hidden is painted in the new form, never the one it left")
    func aHiddenFaceWearsTheClimbAtOnce() {
        func told(_ first: PowerTier, seen: Bool) -> FaceAura {
            var title = FaceMotion(seed: "title", area: .chat)
            for time in [10, 10.05] { _ = Self.frame(&title, at: time, first) }
            return title.frame(at: 10.06, pose: .working, crest: Self.crest(.four), dark: true, seen: seen).aura
        }
        let worn = told(.four, seen: true)
        #expect(told(.three, seen: false) == worn)
        #expect(told(.three, seen: true) != worn, "one on the screen fades from what it wore")
    }

    @Test("a climb the face sees transforms it, lit and bursting, and the show is over when the moment is")
    func aClimbTransforms() throws {
        let move = try #require(Power.standard.moment(from: .rest, to: .two))
        var motion = Self.climbing(from: .one, to: .two)
        let gathering = Self.frame(&motion, at: 10.2, .two)
        #expect(gathering.evolving && !gathering.burst.isEmpty)
        #expect(gathering.sparks.isEmpty, "nothing in the pose flies round a face powering up")
        var time = 10.2
        while time < 10 + move.duration + 0.05 {
            time += 1.0 / 60
            _ = Self.frame(&motion, at: time, .two)
        }
        let after = Self.frame(&motion, at: time + 0.02, .two)
        #expect(!after.evolving && after.burst.isEmpty && after.flash == nil)
    }

    @Test("with flashing lights dimmed the silhouette only brightens toward the blow, and otherwise it strobes")
    func dimmedFlashes() throws {
        let move = try #require(Power.standard.moment(from: .rest, to: .two))
        let evolution = FaceEvolution(from: .rest, to: .two, began: 0, move: move), wear = Power.standard.wear(.send)
        let times = stride(from: 0.0, to: move.impact, by: 1.0 / 240).map { $0 }
        func reversals(_ dimmed: Bool) -> Int {
            let alphas = times.map { wear.flash(wear.instant(evolution, at: $0), dark: true, dimmed: dimmed)?.alpha ?? 0 }
            return zip(alphas, alphas.dropFirst()).filter { $0.0 > $0.1 + 1e-9 }.count
        }
        #expect(reversals(true) == 0)
        #expect(reversals(false) > 6)
    }

    @Test("a first frame, a still face, a fall and a hold never transform")
    func onlyAClimbTransforms() {
        var fresh = FaceMotion(seed: "x", area: .send)
        #expect(!Self.frame(&fresh, at: 1, .five).evolving)
        var still = FaceMotion(seed: "x", area: .send)
        _ = still.frame(at: 1, pose: .working, crest: Self.crest(.one), dark: true, reduceMotion: true)
        #expect(!still.frame(at: 1.1, pose: .working, crest: Self.crest(.five), dark: true, reduceMotion: true).evolving)
        var falling = Self.climbing(from: .five, to: .one)
        #expect(!Self.frame(&falling, at: 10.1, .one).evolving)
        var held = Self.climbing(from: .three, to: .three)
        #expect(!Self.frame(&held, at: 10.1, .three).evolving)
    }

    @Test("a display tick stamped a hair before the frame that began a climb carries the show on, and a clock run far back starts afresh")
    func aLateTickKeepsTheShow() {
        var lifted = FaceMotion(seed: "lifted", area: .send)
        _ = Self.frame(&lifted, at: 100.010, .rest)
        #expect(Self.frame(&lifted, at: 100.0101, .four).evolving)
        #expect(Self.frame(&lifted, at: 100.004, .four).evolving, "the tick due before the lift was drawn")
        #expect(Self.frame(&lifted, at: 100.3, .four).evolving)
        #expect(!Self.frame(&lifted, at: 50, .four).evolving)
    }

    @Test("letting the power down mid-show ends it at once")
    func aFallEndsTheShow() {
        var motion = Self.climbing(from: .rest, to: .four)
        #expect(Self.frame(&motion, at: 10.1, .four).evolving)
        #expect(!Self.frame(&motion, at: 10.15, .rest).evolving)
    }

    @Test("the silhouette is whole on the blow and the new form shows through it soon after")
    func theBlowLandsOnTheImpact() throws {
        for tier in [PowerTier.one, .three, .five] {
            let move = try #require(Power.standard.moment(from: .rest, to: tier))
            var motion = Self.climbing(from: .rest, to: tier)
            var time = 10.0
            while time < 10 + move.impact - 1.0 / 60 {
                time += 1.0 / 60
                _ = Self.frame(&motion, at: time, tier)
            }
            let blow = Self.frame(&motion, at: 10 + move.impact, tier)
            #expect((blow.flash?.alpha ?? 0) > 0.99, "\(tier)")
            let shown = Self.frame(&motion, at: 10 + move.impact + 0.6, tier)
            #expect((shown.flash?.alpha ?? 0) < 0.05, "\(tier)")
        }
    }

    @Test("a further climb while the power gathers carries the same gather on, landing on time")
    func aClimbMidGatherCarriesOn() throws {
        let higher = try #require(Power.standard.moment(from: .rest, to: .two))
        var motion = Self.climbing(from: .rest, to: .one)
        _ = Self.frame(&motion, at: 10.1, .one)
        var time = 10.1
        while time < 10 + higher.impact - 1.0 / 60 {
            time += 1.0 / 60
            _ = Self.frame(&motion, at: time, .two)
        }
        #expect((Self.frame(&motion, at: 10 + higher.impact, .two).flash?.alpha ?? 0) > 0.99)
    }

    @Test("the character swells and shakes as the power gathers, is crushed small for the blow, bursts out past its size and settles")
    func thePowerUp() throws {
        let move = try #require(Power.standard.moment(from: .rest, to: .one))
        let evolution = FaceEvolution(from: .rest, to: .one, began: 0, move: move), wear = Power.standard.wear(.send)
        func hero(at time: Double) -> FaceAffine { wear.hero(wear.instant(evolution, at: time), x: 12) }
        let gathering = stride(from: 0.2, to: move.impact - FireboxShow.crush, by: 0.005).map { hero(at: $0) }
        #expect(gathering.allSatisfy { $0.a > 0.95 }, "it faces front the whole time")
        #expect(gathering.map(\.a).max() ?? 0 > 1.12, "it swells")
        #expect(Set(gathering.map { ($0.tx * 10).rounded() }).count > 6, "and shakes")
        let crushed = hero(at: move.impact - 1e-6)
        #expect(crushed.a < 0.85 && abs(crushed.a - crushed.d) < 0.02, "crushed small, square")
        let burst = hero(at: move.impact + FireboxShow.burstOut)
        #expect(burst.a > 1.3 && abs(burst.a - burst.d) < 1e-9, "bursting out past its size")
        let settled = hero(at: move.duration)
        #expect(abs(settled.a - 1) < 0.02 && abs(settled.ty) < 0.01)
    }

    @Test("the body bursts into shards of light on the blow, all burnt out before the show ends")
    func theBodyBursts() throws {
        let move = try #require(Power.standard.moment(from: .rest, to: .two))
        var motion = Self.climbing(from: .one, to: .two)
        var time = 10.0
        var most = 0
        var shardsLast = -1
        while time < 10 + move.duration {
            time += 1.0 / 60
            let frame = Self.frame(&motion, at: time, .two)
            if time > 10 + move.impact + 0.02, time < 10 + move.impact + 0.2 { most = max(most, frame.burst.front.count) }
            if time > 10 + move.impact + 1.0 { shardsLast = frame.burst.front.count }
        }
        #expect(most >= 26, "the shards and streaks fly out together")
        #expect(shardsLast == 0, "and none outlive the blaze")
    }

    @Test("the flames are thrown far past their size on the blow and never past the room a face has")
    func thePowerOnTheBlow() throws {
        for tier in PowerTier.allCases where tier != .rest {
            let move = try #require(Power.standard.moment(from: .rest, to: tier))
            let evolution = FaceEvolution(from: .rest, to: tier, began: 0, move: move), wear = Power.standard.wear(.send)
            func power(_ charge: Double, at time: Double) -> Double {
                wear.style.show.power(charge, wear.instant(evolution, at: time))
            }
            for charge in stride(from: 0.0, through: 1.0, by: 0.1) {
                #expect(power(charge, at: move.impact / 2) < charge + 1e-9, "drawn in while it gathers")
                let blown = power(charge, at: move.impact)
                #expect(blown > charge + 0.1, "\(tier) at \(charge)")
                let reach = wear.style.aura.light(tier).reach * (0.45 + 0.55 * blown)
                #expect(reach <= 12.5, "\(tier) at \(charge) reaches \(reach)")
                #expect(power(charge, at: move.duration) - charge < 0.25 * (blown - charge))
            }
        }
    }

    @Test("every light the show throws stays inside the room a face leaves its aura")
    func theLightStaysInTheRoom() throws {
        for tier in PowerTier.allCases where tier != .rest {
            let move = try #require(Power.standard.moment(from: .rest, to: tier))
            for dark in [true, false] {
                var motion = Self.climbing(from: .rest, to: tier)
                var time = 10.0
                while time < 10 + move.duration {
                    time += 1.0 / 60
                    let frame = Self.frame(&motion, at: time, tier, dark: dark)
                    for glow in frame.burst.glows {
                        let off = ((glow.x - 12) * (glow.x - 12) + (glow.y - 12) * (glow.y - 12)).squareRoot()
                        #expect(off + glow.radius <= FaceEvolution.reach + 1e-9, "\(tier)'s glow at \(time - 10)")
                    }
                    for light in frame.burst.behind + frame.burst.front {
                        for (x, y) in Self.points(light.outline) {
                            let off = ((x - 12) * (x - 12) + (y - 12) * (y - 12)).squareRoot()
                            #expect(off <= FaceEvolution.reach, "\(tier) at \(time - 10): \(off)")
                        }
                    }
                }
            }
        }
    }

    private static func points(_ outline: BrandOutline) -> [(Double, Double)] {
        outline.steps.compactMap { step in
            switch step {
            case .move(let x, let y), .line(let x, let y), .curve(_, _, _, _, let x, let y): return (x, y)
            case .close: return nil
            }
        }
    }
}

/// The lift every client draws a transforming agent with, proved from its curves: out of the title
/// past its size, held through the show, home at the title's size, and the form's name unseen
/// until the blow.
@Suite struct FaceLiftTests {
    @Test("the face springs out past its size, settles, holds, and lands home at the title's size")
    func theFlight() {
        let duration = 1.6, shrunk = 0.15
        let start = FaceLift.flight(at: 0, duration: duration, shrunk: shrunk)
        #expect(start.share == 0 && abs(start.scale - shrunk) < 1e-9)
        let peak = FaceLift.flight(at: 0.2, duration: duration, shrunk: shrunk)
        #expect(abs(peak.scale - 1.14) < 1e-9)
        let held = FaceLift.flight(at: 0.8, duration: duration, shrunk: shrunk)
        #expect(held.share == 1 && held.scale == 1)
        let end = FaceLift.flight(at: duration, duration: duration, shrunk: shrunk)
        #expect(end.share == 0 && abs(end.scale - shrunk) < 1e-9)
        let samples = stride(from: 0.0, through: duration, by: 0.01).map {
            FaceLift.flight(at: $0, duration: duration, shrunk: shrunk)
        }
        #expect(zip(samples, samples.dropFirst()).allSatisfy { abs($1.scale - $0.scale) < 0.12 && abs($1.share - $0.share) < 0.12 })
        let homeward = samples.suffix(Int(FaceLift.back / 0.01))
        #expect(zip(homeward, homeward.dropFirst()).allSatisfy { $1.share <= $0.share })
    }

    @Test("the form's name is unseen until the blow, slammed in too big, and gone as the face flies home")
    func theShout() {
        let impact = 0.4, duration = 1.55
        let move = PowerMoment(tier: .one, impact: impact, duration: duration)
        func shout(at time: Double) -> (alpha: Double, scale: Double) {
            FaceLift.shout(at: time, move: move, wear: Power.standard.wear(.send))
        }
        #expect(shout(at: impact - 0.01).alpha == 0)
        let landed = shout(at: impact + 0.06)
        #expect(landed.alpha == 1 && landed.scale > 1.2)
        let settled = shout(at: impact + 0.5)
        #expect(settled.alpha == 1 && settled.scale == 1)
        #expect(shout(at: duration).alpha == 0)
    }

    @Test("the lifted face is about a quarter of the chat's smaller side, between 84 and 120 points")
    func theSide() {
        #expect(FaceLift.side(width: 390, height: 844, wear: Power.standard.wear(.send)) == 101)
        #expect(FaceLift.side(width: 200, height: 900, wear: Power.standard.wear(.send)) == 84)
        #expect(FaceLift.side(width: 1400, height: 900, wear: Power.standard.wear(.send)) == 120)
    }
}
