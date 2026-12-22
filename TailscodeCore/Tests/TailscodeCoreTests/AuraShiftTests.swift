import Foundation
import Testing

@testable import TailscodeCore

@Suite("The prompt box reacts the moment a level is picked")
struct AuraShiftTests {
    @Test("Super 1 and 2 crack under the finger and their streaks race out of the blow to the top")
    func climb() throws {
        for form in [AuraForm.gold, .charged] {
            let shift = try #require(AuraShift.between(.plain, form, moved: true))
            let run = try #require(shift.run)
            #expect(shift.way == .up)
            #expect(shift.origin == 0)
            #expect(run.reach == 0.5)
            #expect(run.metal == ComposerAuraLook.of(form)?.metal)
            #expect(shift.swellAt == 0)
            #expect(shift.meets == run.run)
            #expect(shift.swell.peak > 1)
            #expect(shift.bursts)
            #expect(shift.quake == nil && shift.edge == nil && shift.jolt == nil)
        }
    }

    @Test("From Super 3 the blow lands as the streaks meet, the window takes it, and the god forms race its edge too")
    func theWindow() throws {
        for form in [AuraForm.towering, .crimson, .azure] {
            let shift = try #require(AuraShift.between(.plain, form, moved: true))
            #expect(shift.swellAt == shift.meets)
            #expect(shift.jolt == AuraTransformation.of(form)?.jolt)
            #expect(shift.edge == AuraTransformation.of(form)?.edge)
            #expect(shift.edge.map { $0.run == shift.meets } ?? (form == .towering))
        }
    }

    @Test("The hand feels every climb at full strength on its blow, a fall softly, and a step within a form not at all")
    func theHand() throws {
        for form in AuraForm.allCases where form != .plain {
            let shift = try #require(AuraShift.between(.plain, form, moved: true))
            let beats = shift.beats(strength: 1)
            #expect(beats.contains { !$0.isContinuous && $0.start == shift.swellAt && $0.intensity >= 0.9 }, "\(form)")
            #expect(beats.allSatisfy { $0.duration > 0 || !$0.isContinuous })
            #expect(beats.allSatisfy { $0.start + $0.duration <= shift.duration }, "\(form)")
            #expect(beats.contains { !$0.isContinuous && abs($0.start - shift.meets) < 0.001 }, "the streaks meeting is felt")
            #expect(shift.beats(strength: 0).isEmpty)
            let fall = try #require(AuraShift.between(form, .plain, moved: true))
            #expect(!fall.beats(strength: 1).isEmpty)
            #expect(fall.beats(strength: 1).allSatisfy { $0.intensity <= 0.5 && $0.start + $0.duration <= fall.duration })
        }
        #expect(AuraShift.between(.gold, .gold, moved: true)?.beats(strength: 1).isEmpty == true)
    }

    @Test("A rung of a charge moves the box alone and leaves the blow for the release")
    func gathering() throws {
        let shift = try #require(AuraShift.between(.gold, .azure, moved: true))
        let rung = shift.gathering
        #expect(rung.run == shift.run && rung.swell == shift.swell && rung.bursts)
        #expect(rung.edge == nil && rung.jolt == nil && rung.soundStart == nil)
        #expect(rung.beats(strength: 1).isEmpty)
    }

    @Test("A pick starts its form's sound far enough in for the two blows to land together")
    func sound() throws {
        for form in AuraForm.allCases where form != .plain {
            let shift = try #require(AuraShift.between(.plain, form, moved: true))
            let start = try #require(shift.soundStart)
            let impact = try #require(AuraTransformation.of(form)).impact
            #expect(start >= 0)
            #expect(abs(start + shift.swellAt - impact) < 0.05)
            #expect(AuraShift.between(form, .plain, moved: true)?.soundStart == nil)
        }
    }

    @Test("Super 3 shudders on the way up, and Blue laps the whole box and glitters")
    func theirOwnManner() throws {
        #expect(AuraShift.between(.charged, .towering, moved: true)?.quake != nil)
        let blue = try #require(AuraShift.between(.crimson, .azure, moved: true))
        #expect(blue.run?.reach == 1)
        #expect(blue.run?.glitters == true)
        #expect(blue.run?.sparks.isEmpty == false)
        let god = try #require(AuraShift.between(.gold, .crimson, moved: true)?.run)
        let gold = try #require(AuraShift.between(.plain, .gold, moved: true)?.run)
        #expect(god.run < gold.run)
    }

    @Test("A fall drains the old form's light from the top down while the box breathes out, and throws nothing")
    func fall() throws {
        let shift = try #require(AuraShift.between(.azure, .gold, moved: true))
        #expect(shift.way == .down)
        #expect(shift.form == .gold)
        #expect(shift.origin == 0.5)
        #expect(shift.run?.metal == ComposerAuraLook.of(.azure)?.metal)
        #expect(shift.swell.peak < 1)
        #expect(!shift.bursts)
        #expect(AuraShift.between(.gold, .plain, moved: true)?.run != nil)
    }

    @Test("A step within one form nudges the box, and no step does nothing")
    func across() {
        #expect(AuraShift.between(.plain, .plain, moved: true)?.way == .across)
        #expect(AuraShift.between(.plain, .plain, moved: true)?.run == nil)
        #expect(AuraShift.between(.gold, .gold, moved: false) == nil)
    }

    @Test("The breath leaves the box its own size at both ends, peaks early and settles past it once")
    func breath() throws {
        let swell = try #require(AuraShift.between(.plain, .azure, moved: true)).swell
        #expect(swell.scale(at: 0) == 1)
        #expect(swell.scale(at: swell.duration) == 1)
        let samples = (1..<100).map { swell.scale(at: swell.duration * Double($0) / 100) }
        let top = try #require(samples.max())
        #expect(abs(top - swell.peak) < 0.002)
        #expect(samples.contains { $0 < 1 })
        #expect(samples.allSatisfy { $0 > 1 - (swell.peak - 1) })
    }

    @Test("One timeline holds the shudder and the breath, the box at rest where it starts and ends")
    func stance() throws {
        let shift = try #require(AuraShift.between(.gold, .towering, moved: true))
        #expect(shift.stance(at: 0) == (0, 1))
        #expect(shift.stance(at: shift.duration) == (0, 1))
        let quake = try #require(shift.quake)
        #expect((1..<20).contains { shift.stance(at: quake.duration * Double($0) / 20).offset != 0 })
        #expect(shift.stance(at: shift.swellAt + shift.swell.duration * 0.22).scale == shift.swell.peak)
    }

    @Test("Every shift is over in under a second, so the next pick never waits on it")
    func short() {
        for old in AuraForm.allCases {
            for new in AuraForm.allCases {
                guard let shift = AuraShift.between(old, new, moved: true) else { continue }
                #expect(shift.duration < 1)
            }
        }
    }
}
