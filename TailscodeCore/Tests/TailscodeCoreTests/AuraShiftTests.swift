import Foundation
import Testing

@testable import TailscodeCore

@Suite("The prompt box reacts the moment a level is picked")
struct AuraShiftTests {
    @Test("Flare and Blaze crack under the finger and their streaks race out of the blow to the top")
    func climb() throws {
        for tier in [PowerTier.one, .two] {
            let shift = try #require(Power.standard.shift(from: .rest, to: tier, moved: true))
            let run = try #require(shift.run)
            #expect(shift.way == .up)
            #expect(shift.origin == 0)
            #expect(run.reach == 0.5)
            #expect(run.metal == Power.standard.ring(tier)?.metal)
            #expect(shift.swellAt == 0)
            #expect(shift.meets == run.run)
            #expect(shift.swell.peak > 1)
            #expect(shift.bursts)
            #expect(shift.quake == nil && shift.edge == nil && shift.jolt == nil)
        }
    }

    @Test("From Inferno the blow lands as the streaks meet, the window takes it, and the last two forms race its edge too")
    func theWindow() throws {
        for tier in [PowerTier.three, .four, .five] {
            let shift = try #require(Power.standard.shift(from: .rest, to: tier, moved: true))
            #expect(shift.swellAt == shift.meets)
            #expect(shift.jolt == Power.standard.moment(from: .rest, to: tier)?.jolt)
            #expect(shift.edge == Power.standard.moment(from: .rest, to: tier)?.edge)
            #expect(shift.edge.map { $0.run == shift.meets } ?? (tier == .three))
        }
    }

    @Test("The hand feels every climb at full strength on its blow, a fall softly, and a step within a form not at all")
    func theHand() throws {
        for tier in PowerTier.allCases where tier != .rest {
            let shift = try #require(Power.standard.shift(from: .rest, to: tier, moved: true))
            let beats = shift.beats(strength: 1)
            #expect(beats.contains { !$0.isContinuous && $0.start == shift.swellAt && $0.intensity >= 0.9 }, "\(tier)")
            #expect(beats.allSatisfy { $0.duration > 0 || !$0.isContinuous })
            #expect(beats.allSatisfy { $0.start + $0.duration <= shift.duration }, "\(tier)")
            #expect(beats.contains { !$0.isContinuous && abs($0.start - shift.meets) < 0.001 }, "the streaks meeting is felt")
            #expect(shift.beats(strength: 0).isEmpty)
            let fall = try #require(Power.standard.shift(from: tier, to: .rest, moved: true))
            #expect(!fall.beats(strength: 1).isEmpty)
            #expect(fall.beats(strength: 1).allSatisfy { $0.intensity <= 0.5 && $0.start + $0.duration <= fall.duration })
        }
        #expect(Power.standard.shift(from: .one, to: .one, moved: true)?.beats(strength: 1).isEmpty == true)
    }

    @Test("A rung of a charge moves the box alone and leaves the blow for the release")
    func gathering() throws {
        let shift = try #require(Power.standard.shift(from: .one, to: .five, moved: true))
        let rung = shift.gathering
        #expect(rung.run == shift.run && rung.swell == shift.swell && rung.bursts)
        #expect(rung.edge == nil && rung.jolt == nil && rung.sound == nil)
        #expect(rung.beats(strength: 1).isEmpty)
    }

    @Test("A pick starts its form's sound far enough in for the two blows to land together")
    func sound() throws {
        var setting = PowerSetting.standard
        setting[.sound].isOn = true
        let heard = Power(setting)
        for tier in PowerTier.lit {
            let shift = try #require(heard.shift(from: .rest, to: tier, moved: true))
            let cue = try #require(shift.sound)
            let impact = try #require(Power.standard.moment(from: .rest, to: tier)).impact
            #expect(cue.start >= 0 && cue.tier == tier && cue.gain > 0)
            #expect(abs(cue.start + shift.swellAt - impact) < 0.05)
            #expect(heard.shift(from: tier, to: .rest, moved: true)?.sound == nil)
            #expect(Power.standard.shift(from: .rest, to: tier, moved: true)?.sound == nil, "silent until it is asked for")
        }
    }

    @Test("Inferno shudders on the way up, and Bluefire laps the whole box and glitters")
    func theirOwnManner() throws {
        #expect(Power.standard.shift(from: .two, to: .three, moved: true)?.quake != nil)
        let blue = try #require(Power.standard.shift(from: .four, to: .five, moved: true))
        #expect(blue.run?.reach == 1)
        #expect(blue.run?.glitters == true)
        #expect(blue.run?.sparks.isEmpty == false)
        let redline = try #require(Power.standard.shift(from: .one, to: .four, moved: true)?.run)
        let gold = try #require(Power.standard.shift(from: .rest, to: .one, moved: true)?.run)
        #expect(redline.run < gold.run)
    }

    @Test("A fall drains the old form's light from the top down while the box breathes out, and throws nothing")
    func fall() throws {
        let shift = try #require(Power.standard.shift(from: .five, to: .one, moved: true))
        #expect(shift.way == .down)
        #expect(shift.tier == .one)
        #expect(shift.origin == 0.5)
        #expect(shift.run?.metal == Power.standard.ring(.five)?.metal)
        #expect(shift.swell.peak < 1)
        #expect(!shift.bursts)
        #expect(Power.standard.shift(from: .one, to: .rest, moved: true)?.run != nil)
    }

    @Test("A step within one form nudges the box, and no step does nothing")
    func across() {
        #expect(Power.standard.shift(from: .rest, to: .rest, moved: true)?.way == .across)
        #expect(Power.standard.shift(from: .rest, to: .rest, moved: true)?.run == nil)
        #expect(Power.standard.shift(from: .one, to: .one, moved: false) == nil)
    }

    @Test("The breath leaves the box its own size at both ends, peaks early and settles past it once")
    func breath() throws {
        let swell = try #require(Power.standard.shift(from: .rest, to: .five, moved: true)).swell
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
        let shift = try #require(Power.standard.shift(from: .one, to: .three, moved: true))
        #expect(shift.stance(at: 0) == (0, 1))
        #expect(shift.stance(at: shift.duration) == (0, 1))
        let quake = try #require(shift.quake)
        #expect((1..<20).contains { shift.stance(at: quake.duration * Double($0) / 20).offset != 0 })
        #expect(shift.stance(at: shift.swellAt + shift.swell.duration * 0.22).scale == shift.swell.peak)
    }

    @Test("Every shift is over in under a second, so the next pick never waits on it")
    func short() {
        for old in PowerTier.allCases {
            for new in PowerTier.allCases {
                guard let shift = Power.standard.shift(from: old, to: new, moved: true) else { continue }
                #expect(shift.duration < 1)
            }
        }
    }
}
