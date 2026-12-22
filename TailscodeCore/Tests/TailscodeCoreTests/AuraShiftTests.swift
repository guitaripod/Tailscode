import Foundation
import Testing

@testable import TailscodeCore

@Suite("The prompt box reacts the moment a level is picked")
struct AuraShiftTests {
    @Test("A climb races the new form's metal from the bottom to the top, then the box breathes in and bursts")
    func climb() throws {
        let shift = try #require(AuraShift.between(.plain, .charged, moved: true))
        let run = try #require(shift.run)
        #expect(shift.way == .up)
        #expect(shift.origin == 0)
        #expect(run.reach == 0.5)
        #expect(run.metal == ComposerAuraLook.of(.charged)?.metal)
        #expect(shift.swellAt == run.run)
        #expect(shift.swell.peak > 1)
        #expect(shift.bursts)
        #expect(shift.quake == nil)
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

    @Test("Every shift is over in about half a second, so a slide sees every rung")
    func short() {
        for old in AuraForm.allCases {
            for new in AuraForm.allCases {
                guard let shift = AuraShift.between(old, new, moved: true) else { continue }
                #expect(shift.duration <= 0.75)
            }
        }
    }
}
