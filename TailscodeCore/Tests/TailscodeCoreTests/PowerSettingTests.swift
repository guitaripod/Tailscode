import Foundation
import Testing

@testable import TailscodeCore

/// What a person decides about power, proved from what comes out of it: where it shows, how strongly
/// and in which style, that an area turned off shows nothing and costs nothing, and that what was
/// saved by an older or a newer version is read rather than lost.
@Suite("Power as a person sets it")
struct PowerSettingTests {
    private static func written(_ setting: PowerSetting) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(setting), as: UTF8.self)
    }

    private static func read(_ json: String) throws -> PowerSetting {
        try JSONDecoder().decode(PowerSetting.self, from: Data(json.utf8))
    }

    /// Power with everything but `areas` turned off.
    private static func only(_ areas: PowerArea...) -> Power {
        var setting = PowerSetting.standard
        for area in PowerArea.allCases { setting[area].isOn = areas.contains(area) }
        return Power(setting)
    }

    @Test("every area is met once in Settings, in words of its own")
    func theAreas() {
        #expect(PowerArea.Group.allCases.flatMap(\.areas).sorted { $0.rawValue < $1.rawValue } == PowerArea.allCases.sorted { $0.rawValue < $1.rawValue })
        #expect(Set(PowerArea.allCases.map(\.title)).count == PowerArea.allCases.count)
        #expect(PowerArea.allCases.allSatisfy { !$0.detail.isEmpty && $0.range.contains(PowerSetting.shipped($0).strength) })
        #expect(PowerArea.Group.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test("it ships as it was drawn everywhere, with the sounds waiting to be asked for")
    func shipped() throws {
        let setting = PowerSetting.standard
        #expect(setting.isOn && !setting.isMixed() && setting.style == PowerStyle.standard.id)
        for area in PowerArea.allCases {
            #expect(setting[area].isOn == (area != .sound) && (area == .sound || setting[area].strength == 1), "\(area)")
        }
        #expect(PowerPreset.worn(by: setting) == .standard)
        #expect(try Self.written(setting) == #"{"dials":{},"isOn":true,"style":"super"}"#, "nothing is kept of what nobody changed")
    }

    @Test("only what was changed is kept, and it comes back as it went")
    func roundTrip() throws {
        var setting = PowerSetting.standard
        setting[.lists].strength = 0.5
        setting[.window].isOn = false
        setting[.touch].style = PowerStyle.ID(rawValue: "runes")
        #expect(try Self.read(try Self.written(setting)) == setting)
        setting[.lists].strength = 1
        setting[.window].isOn = true
        setting[.touch].style = nil
        #expect(setting == .standard)
    }

    @Test("an area, a style or a value this version does not know is lived with and kept for the one that does")
    func fromAnotherVersion() throws {
        let later = #"{"dials":{"hologram":{"isOn":false,"strength":1.5,"style":"plasma"},"lists":{"strength":0.5}},"isOn":true,"style":"plasma"}"#
        let setting = try Self.read(later)
        #expect(setting[.lists].isOn && setting[.lists].strength == 0.5 && setting[.box].isOn)
        #expect(setting.style(of: .box) == .standard && !setting.isMixed())
        #expect(Power(setting).ring(.top) == Power.standard.ring(.top))
        let again = try Self.written(setting)
        #expect(again.contains("hologram") && again.contains("plasma"))
        let broken = try Self.read(#"{"dials":7,"isOn":"yes","style":null}"#)
        #expect(broken == .standard)
        #expect(try Self.read("{}") == .standard)
    }

    @Test("one area nobody can read costs no other its setting")
    func oneBrokenDial() throws {
        let setting = try Self.read(#"{"dials":{"lists":null,"chat":7,"box":{"strength":0.5},"window":{"isOn":false}}}"#)
        #expect(setting[.box].strength == 0.5 && !setting[.window].isOn)
        #expect(setting[.lists] == PowerDial() && setting[.chat] == PowerDial())
    }

    @Test("a strength is held to what its area can take")
    func held() throws {
        var setting = PowerSetting.standard
        for area in PowerArea.allCases {
            setting[area].strength = 90
            #expect(setting[area].strength == area.range.upperBound)
            setting[area].strength = -4
            #expect(setting[area].strength == area.range.lowerBound)
            setting[area].strength = .nan
            #expect(setting[area].strength == PowerSetting.shipped(area).strength)
        }
        #expect(try Self.read(#"{"dials":{"box":{"strength":400}}}"#)[.box].strength == PowerArea.box.range.upperBound)
    }

    @Test("a preset turns everything but the sounds and the styles, and is told apart from a person's own")
    func presets() {
        var mine = PowerSetting.standard
        mine[.sound].isOn = true
        mine[.sound].strength = 0.3
        mine[.box].style = PowerStyle.ID(rawValue: "runes")
        for preset in PowerPreset.allCases {
            let turned = preset.applied(to: mine)
            #expect(turned[.sound] == mine[.sound] && turned[.box].style == mine[.box].style)
            #expect(PowerPreset.worn(by: turned) == preset, "\(preset)")
            #expect(!preset.title.isEmpty)
        }
        mine[.lists].strength = 0.33
        #expect(PowerPreset.worn(by: mine) == nil)
        var off = PowerSetting.standard
        off.isOn = false
        #expect(PowerPreset.worn(by: off) == nil && PowerPreset.subtle.applied(to: off).isOn)
        let subtle = Power(PowerPreset.subtle.applied(to: .standard)), most = Power(PowerPreset.most.applied(to: .standard))
        #expect(subtle.ring(.one)!.strength < Power.standard.ring(.one)!.strength)
        #expect(most.ring(.one)!.strength > Power.standard.ring(.one)!.strength)
        #expect(!subtle.isOn(.window) && most.isOn(.window))
    }

    @Test("dressing everything in one style takes off what an area wore of its own")
    func dressing() {
        var setting = PowerSetting.standard
        setting[.box].style = PowerStyle.ID(rawValue: "runes")
        setting[.lists].strength = 0.5
        setting.wear(PowerStyle.superForms.id)
        #expect(!setting.isMixed() && setting[.box].style == nil && setting[.lists].strength == 0.5)
    }

    @Test("with power off nothing is drawn, played, tapped or called out anywhere")
    func allOff() {
        var off = PowerSetting.standard
        off[.sound].isOn = true
        off.isOn = false
        for power in [Power(off), Self.only()] {
            for tier in PowerTier.allCases {
                #expect(power.ring(tier) == nil && power.fire(tier) == nil && power.title(tier) == nil)
                #expect(power.callout(tier, dark: true) == nil)
                #expect(power.moment(from: .rest, to: tier) == nil)
                for other in PowerTier.allCases { #expect(power.shift(from: tier, to: other, moved: true) == nil) }
                let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude, tier: tier)
                #expect(FaceMotion.still(.working, crest: crest, dark: true, power: power).aura.isEmpty)
            }
        }
    }

    @Test("each area turned off takes its own part away and leaves the rest as it was")
    func oneOff() throws {
        for area in PowerArea.allCases {
            var setting = PowerSetting.standard
            setting[.sound].isOn = true
            let whole = Power(setting)
            setting[area].isOn = false
            let power = Power(setting)
            let move = try #require(power.moment(from: .rest, to: .five)), all = try #require(whole.moment(from: .rest, to: .five))
            let pick = try #require(power.shift(from: .rest, to: .five, moved: true)), every = try #require(whole.shift(from: .rest, to: .five, moved: true))
            #expect((power.ring(.five) == whole.ring(.five)) == (area != .box) && (power.ring(.five) == nil) == (area == .box))
            #expect((power.fire(.five) == nil) == (area == .arena))
            #expect(move.lifts == (area != .send) && (move.edge == nil) == (area == .window) && (move.jolt == nil) == (area == .window))
            #expect((move.sound == nil) == (area == .sound) && move.touch.isEmpty == (area == .touch))
            #expect(move.impact == all.impact && move.duration == all.duration, "\(area): the blow never moves")
            #expect((pick.run == nil) == (area == .pick) && pick.bursts == (area != .pick))
            #expect((pick.edge == nil) == (area == .window) && (pick.sound == nil) == (area == .sound) && pick.touch.isEmpty == (area == .touch))
            #expect(pick.swellAt == every.swellAt && pick.meets == every.meets, "\(area): nor does a pick's")
            #expect((power.title(.five) == nil) == (area == .names))
            for place in [PowerArea.lists, .chat] {
                let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude, tier: .five)
                let still = FaceMotion.still(.working, crest: crest, dark: true, area: place, power: power)
                #expect(still.aura.isEmpty == (area == place), "\(area) in \(place)")
            }
        }
    }

    @Test("what is left of a moment when only one area is on is that area's alone, and nothing at all when it has none")
    func oneOn() throws {
        #expect(Self.only(.window).moment(from: .rest, to: .one) == nil, "the first tier never touches the window")
        let edge = try #require(Self.only(.window).moment(from: .rest, to: .five))
        #expect(!edge.lifts && edge.edge != nil && edge.touch.isEmpty && edge.sound == nil && edge.quake == nil)
        let hand = try #require(Self.only(.touch).moment(from: .rest, to: .one))
        #expect(!hand.lifts && !hand.touch.isEmpty && hand.edge == nil)
        #expect(Self.only(.lists).moment(from: .rest, to: .five) == nil && Self.only(.box).shift(from: .rest, to: .five, moved: true) == nil)
        #expect(Self.only(.touch).shift(from: .one, to: .one, moved: true) == nil, "a step within a tier has nothing for the hand")
    }

    @Test("turned down everything shows less and turned up more, and as drawn nothing moves by a bit")
    func strengths() throws {
        func turned(_ strength: Double) -> Power {
            var setting = PowerSetting.standard
            for area in PowerArea.allCases where area.isGraded && area != .sound { setting[area].strength = strength }
            return Power(setting)
        }
        func bright(_ power: Power, _ tier: PowerTier) -> Double {
            let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude, tier: tier)
            let aura = FaceMotion.still(.working, crest: crest, dark: true, power: power).aura
            return (aura.behind + aura.front).map(\.alpha).reduce(0, +) + aura.glows.map(\.alpha).reduce(0, +)
        }
        let steps = stride(from: 0.2, through: 2, by: 0.2).map(turned)
        for tier in PowerTier.lit {
            for (less, more) in zip(steps, steps.dropFirst()) {
                #expect(less.ring(tier)!.strength < more.ring(tier)!.strength && less.ring(tier)!.weight < more.ring(tier)!.weight)
                #expect(less.fire(tier)!.alpha <= more.fire(tier)!.alpha && less.fire(tier)!.reach < more.fire(tier)!.reach)
                #expect(bright(less, tier) < bright(more, tier), "\(tier)")
                #expect(less.moment(from: .rest, to: tier)!.impact == more.moment(from: .rest, to: tier)!.impact)
                let soft = less.moment(from: .rest, to: tier)!, hard = more.moment(from: .rest, to: tier)!
                #expect((soft.jolt?.amplitude ?? 0) <= (hard.jolt?.amplitude ?? 0) && (soft.edge?.line ?? 0) <= (hard.edge?.line ?? 0))
                #expect(soft.touch.map(\.intensity).reduce(0, +) <= hard.touch.map(\.intensity).reduce(0, +))
                let small = less.shift(from: .rest, to: tier, moved: true)!, large = more.shift(from: .rest, to: tier, moved: true)!
                #expect(small.swell.peak < large.swell.peak && small.swellAt == large.swellAt)
            }
            #expect(turned(1).ring(tier) == Power.standard.ring(tier) && turned(1).fire(tier) == Power.standard.fire(tier))
            #expect(turned(1).moment(from: .rest, to: tier) == Power.standard.moment(from: .rest, to: tier))
        }
        #expect(FaceLift.side(width: 390, height: 844, wear: turned(0.2).wear(.send)) < FaceLift.side(width: 390, height: 844, wear: Power.standard.wear(.send)))
        #expect(FaceLift.side(width: 390, height: 844, wear: turned(2).wear(.send)) <= 390 * 0.42 + 1)
    }

    @Test("a slider moved never makes a sound again, and a voice changed does")
    func soundsAreKept() throws {
        var setting = PowerSetting.standard
        setting[.sound].isOn = true
        let before = try #require(Power(setting).moment(from: .rest, to: .five)?.sound)
        for area in PowerArea.allCases { setting[area].strength = 0.4 }
        setting[.sound].strength = 0.5
        let after = try #require(Power(setting).moment(from: .rest, to: .five)?.sound)
        #expect(before.key == after.key && after.gain == 0.25)
    }

    @Test("the sounds' old switch and volume are taken over until power has a setting of its own")
    func soundsTakenOver() throws {
        let name = "power-setting-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(PowerStore.saved(in: defaults) == .standard)
        defaults.set(true, forKey: PowerStore.soundsKey)
        defaults.set(0.4, forKey: PowerStore.volumeKey)
        let seeded = PowerStore.saved(in: defaults)
        #expect(seeded[.sound].isOn && seeded[.sound].strength == 0.4 && seeded[.lists] == PowerSetting.shipped(.lists))
        defaults.set(try JSONEncoder().encode(PowerSetting.standard), forKey: PowerStore.key)
        #expect(PowerStore.saved(in: defaults) == .standard, "and never again after that")
        defaults.set(Data("not a setting".utf8), forKey: PowerStore.key)
        #expect(PowerStore.saved(in: defaults)[.sound].isOn)
    }

    @Test("a change is worn at once, saved and told of, and no change is none of them")
    func theStore() async throws {
        let unknown = PowerStyle.ID(rawValue: "a style from later")
        PowerStore.update { $0[.arena].style = nil }
        let before = PowerStore.current
        defer { PowerStore.update { $0[.arena].style = nil } }
        PowerStore.update { _ in }
        #expect(PowerStore.current === before, "nothing changed, so nothing is worked out again")
        PowerStore.update { $0[.arena].style = unknown }
        #expect(PowerStore.current !== before && PowerStore.current.setting[.arena].style == unknown)
        #expect(PowerStore.saved(in: .standard)[.arena].style == unknown)
    }
}
