import Foundation
import Testing

@testable import TailscodeCore

/// The face's transformation, proved from the frames a client draws: it plays only for a climb the
/// face sees, gathers and lands on the transformation's own blow, keeps its light in the room a
/// face has, and is gone when the moment is.
@Suite struct FaceEvolutionTests {
    private static func crest(_ form: AuraForm) -> AgentCrest {
        AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, form: form)
    }

    /// A face that has worn `from` for a moment and climbs to `to` at `start`.
    private static func climbing(from: AuraForm, to: AuraForm, at start: Double = 10) -> FaceMotion {
        var motion = FaceMotion(seed: "evolution")
        _ = motion.frame(at: start - 0.5, pose: .working, crest: crest(from), dark: true, transforms: true)
        _ = motion.frame(at: start - 0.02, pose: .working, crest: crest(from), dark: true, transforms: true)
        _ = motion.frame(at: start, pose: .working, crest: crest(to), dark: true, transforms: true)
        return motion
    }

    private static func frame(
        _ motion: inout FaceMotion, at time: Double, _ form: AuraForm, dark: Bool = true, transforms: Bool = true
    ) -> FaceFrame {
        motion.frame(at: time, pose: .working, crest: crest(form), dark: dark, transforms: transforms)
    }

    @Test("a face not told it transforms takes a climb's fire without a show, and one long undrawn just wears it")
    func onlyTheLiftedFaceTransforms() {
        var row = FaceMotion(seed: "row")
        _ = Self.frame(&row, at: 10, .gold, transforms: false)
        _ = Self.frame(&row, at: 10.05, .gold, transforms: false)
        var time = 10.1
        var frames: [FaceFrame] = []
        while time < 13 {
            frames.append(Self.frame(&row, at: time, .azure, transforms: false))
            time += 1.0 / 30
        }
        #expect(frames.allSatisfy { !$0.evolving && $0.burst.isEmpty && $0.flash == nil })
        var away = FaceMotion(seed: "away")
        _ = Self.frame(&away, at: 10, .gold, transforms: false)
        let back = Self.frame(&away, at: 40, .azure, transforms: false)
        var settled = FaceMotion(seed: "away")
        _ = Self.frame(&settled, at: 10, .azure, transforms: false)
        let worn = Self.frame(&settled, at: 40, .azure, transforms: false)
        #expect(back.aura == worn.aura, "a face back on screen wears the new form at once")
    }

    @Test("a climb the face sees transforms it, lit and bursting, and the show is over when the moment is")
    func aClimbTransforms() throws {
        let move = try #require(AuraTransformation.of(.charged))
        var motion = Self.climbing(from: .gold, to: .charged)
        let gathering = Self.frame(&motion, at: 10.2, .charged)
        #expect(gathering.evolving && !gathering.burst.isEmpty)
        #expect(gathering.sparks.isEmpty, "nothing in the pose flies round a face powering up")
        var time = 10.2
        while time < 10 + move.duration + 0.05 {
            time += 1.0 / 60
            _ = Self.frame(&motion, at: time, .charged)
        }
        let after = Self.frame(&motion, at: time + 0.02, .charged)
        #expect(!after.evolving && after.burst.isEmpty && after.flash == nil)
    }

    @Test("with flashing lights dimmed the silhouette only brightens toward the blow, and otherwise it strobes")
    func dimmedFlashes() throws {
        let move = try #require(AuraTransformation.of(.charged))
        let show = FaceEvolution(from: .plain, to: .charged, began: 0, move: move)
        let times = stride(from: 0.0, to: move.impact, by: 1.0 / 240).map { $0 }
        func reversals(_ dimmed: Bool) -> Int {
            let alphas = times.map { show.flash(at: $0, dark: true, dimmed: dimmed)?.alpha ?? 0 }
            return zip(alphas, alphas.dropFirst()).filter { $0.0 > $0.1 + 1e-9 }.count
        }
        #expect(reversals(true) == 0)
        #expect(reversals(false) > 6)
    }

    @Test("a first frame, a still face, a fall and a hold never transform")
    func onlyAClimbTransforms() {
        var fresh = FaceMotion(seed: "x")
        #expect(!Self.frame(&fresh, at: 1, .azure).evolving)
        var still = FaceMotion(seed: "x")
        _ = still.frame(at: 1, pose: .working, crest: Self.crest(.gold), dark: true, reduceMotion: true)
        #expect(!still.frame(at: 1.1, pose: .working, crest: Self.crest(.azure), dark: true, reduceMotion: true).evolving)
        var falling = Self.climbing(from: .azure, to: .gold)
        #expect(!Self.frame(&falling, at: 10.1, .gold).evolving)
        var held = Self.climbing(from: .towering, to: .towering)
        #expect(!Self.frame(&held, at: 10.1, .towering).evolving)
    }

    @Test("a display tick stamped a hair before the frame that began a climb carries the show on, and a clock run far back starts afresh")
    func aLateTickKeepsTheShow() {
        var lifted = FaceMotion(seed: "lifted")
        _ = Self.frame(&lifted, at: 100.010, .plain)
        #expect(Self.frame(&lifted, at: 100.0101, .crimson).evolving)
        #expect(Self.frame(&lifted, at: 100.004, .crimson).evolving, "the tick due before the lift was drawn")
        #expect(Self.frame(&lifted, at: 100.3, .crimson).evolving)
        #expect(!Self.frame(&lifted, at: 50, .crimson).evolving)
    }

    @Test("letting the power down mid-show ends it at once")
    func aFallEndsTheShow() {
        var motion = Self.climbing(from: .plain, to: .crimson)
        #expect(Self.frame(&motion, at: 10.1, .crimson).evolving)
        #expect(!Self.frame(&motion, at: 10.15, .plain).evolving)
    }

    @Test("the silhouette is whole on the blow and the new form shows through it soon after")
    func theBlowLandsOnTheImpact() throws {
        for form in [AuraForm.gold, .towering, .azure] {
            let move = try #require(AuraTransformation.of(form))
            var motion = Self.climbing(from: .plain, to: form)
            var time = 10.0
            while time < 10 + move.impact - 1.0 / 60 {
                time += 1.0 / 60
                _ = Self.frame(&motion, at: time, form)
            }
            let blow = Self.frame(&motion, at: 10 + move.impact, form)
            #expect((blow.flash?.alpha ?? 0) > 0.99, "\(form)")
            let shown = Self.frame(&motion, at: 10 + move.impact + 0.6, form)
            #expect((shown.flash?.alpha ?? 0) < 0.05, "\(form)")
        }
    }

    @Test("a further climb while the power gathers carries the same gather on, landing on time")
    func aClimbMidGatherCarriesOn() throws {
        let higher = try #require(AuraTransformation.of(.charged))
        var motion = Self.climbing(from: .plain, to: .gold)
        _ = Self.frame(&motion, at: 10.1, .gold)
        var time = 10.1
        while time < 10 + higher.impact - 1.0 / 60 {
            time += 1.0 / 60
            _ = Self.frame(&motion, at: time, .charged)
        }
        #expect((Self.frame(&motion, at: 10 + higher.impact, .charged).flash?.alpha ?? 0) > 0.99)
    }

    @Test("the character swells and shakes as the power gathers, is crushed small for the blow, bursts out past its size and settles")
    func thePowerUp() throws {
        let move = try #require(AuraTransformation.of(.gold))
        let show = FaceEvolution(from: .plain, to: .gold, began: 0, move: move)
        let gathering = stride(from: 0.2, to: move.impact - FaceEvolution.crush, by: 0.005).map { show.hero(at: $0, x: 12) }
        #expect(gathering.allSatisfy { $0.a > 0.95 }, "it faces front the whole time")
        #expect(gathering.map(\.a).max() ?? 0 > 1.12, "it swells")
        #expect(Set(gathering.map { ($0.tx * 10).rounded() }).count > 6, "and shakes")
        let crushed = show.hero(at: move.impact - 1e-6, x: 12)
        #expect(crushed.a < 0.85 && abs(crushed.a - crushed.d) < 0.02, "crushed small, square")
        let burst = show.hero(at: move.impact + FaceEvolution.burstOut, x: 12)
        #expect(burst.a > 1.3 && abs(burst.a - burst.d) < 1e-9, "bursting out past its size")
        let settled = show.hero(at: move.duration, x: 12)
        #expect(abs(settled.a - 1) < 0.02 && abs(settled.ty) < 0.01)
    }

    @Test("the body bursts into shards of light on the blow, all burnt out before the show ends")
    func theBodyBursts() throws {
        let move = try #require(AuraTransformation.of(.charged))
        var motion = Self.climbing(from: .gold, to: .charged)
        var time = 10.0
        var most = 0
        var shardsLast = -1
        while time < 10 + move.duration {
            time += 1.0 / 60
            let frame = Self.frame(&motion, at: time, .charged)
            if time > 10 + move.impact + 0.02, time < 10 + move.impact + 0.2 { most = max(most, frame.burst.front.count) }
            if time > 10 + move.impact + 1.0 { shardsLast = frame.burst.front.count }
        }
        #expect(most >= 26, "the shards and streaks fly out together")
        #expect(shardsLast == 0, "and none outlive the blaze")
    }

    @Test("the flames are thrown far past their size on the blow and never past the room a face has")
    func thePowerOnTheBlow() throws {
        for form in AuraForm.allCases where form != .plain {
            let move = try #require(AuraTransformation.of(form))
            let show = FaceEvolution(from: .plain, to: form, began: 0, move: move)
            for charge in stride(from: 0.0, through: 1.0, by: 0.1) {
                #expect(show.power(charge, at: move.impact / 2) < charge + 1e-9, "drawn in while it gathers")
                let blown = show.power(charge, at: move.impact)
                #expect(blown > charge + 0.1, "\(form) at \(charge)")
                let reach = AuraLook.of(form).reach * (0.45 + 0.55 * blown)
                #expect(reach <= 12.5, "\(form) at \(charge) reaches \(reach)")
                #expect(show.power(charge, at: move.duration) - charge < 0.25 * (blown - charge))
            }
        }
    }

    @Test("every light the show throws stays inside the room a face leaves its aura")
    func theLightStaysInTheRoom() throws {
        for form in AuraForm.allCases where form != .plain {
            let move = try #require(AuraTransformation.of(form))
            for dark in [true, false] {
                var motion = Self.climbing(from: .plain, to: form)
                var time = 10.0
                while time < 10 + move.duration {
                    time += 1.0 / 60
                    let frame = Self.frame(&motion, at: time, form, dark: dark)
                    for glow in frame.burst.glows {
                        let off = ((glow.x - 12) * (glow.x - 12) + (glow.y - 12) * (glow.y - 12)).squareRoot()
                        #expect(off + glow.radius <= FaceEvolution.reach + 1e-9, "\(form)'s glow at \(time - 10)")
                    }
                    for light in frame.burst.behind + frame.burst.front {
                        for (x, y) in Self.points(light.outline) {
                            let off = ((x - 12) * (x - 12) + (y - 12) * (y - 12)).squareRoot()
                            #expect(off <= FaceEvolution.reach, "\(form) at \(time - 10): \(off)")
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
        #expect(FaceLift.shout(at: impact - 0.01, impact: impact, duration: duration).alpha == 0)
        let landed = FaceLift.shout(at: impact + 0.06, impact: impact, duration: duration)
        #expect(landed.alpha == 1 && landed.scale > 1.2)
        let settled = FaceLift.shout(at: impact + 0.5, impact: impact, duration: duration)
        #expect(settled.alpha == 1 && settled.scale == 1)
        #expect(FaceLift.shout(at: duration, impact: impact, duration: duration).alpha == 0)
    }

    @Test("the lifted face is about a quarter of the chat's smaller side, between 84 and 120 points")
    func theSide() {
        #expect(FaceLift.side(width: 390, height: 844) == 101)
        #expect(FaceLift.side(width: 200, height: 900) == 84)
        #expect(FaceLift.side(width: 1400, height: 900) == 120)
    }
}
