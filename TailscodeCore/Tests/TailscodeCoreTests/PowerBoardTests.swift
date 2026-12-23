import Foundation
import Testing

@testable import TailscodeCore

/// The Power page every client draws, proved as one list: each area is on it once with the control
/// it takes, what it says stands where the setting stands, and what a control plays as it is let go
/// is the thing it turned.
@Suite("The page power is set on")
struct PowerBoardTests {
    @Test("every area is on the page once, in the order a person meets them, touch only where there is a hand to feel it and the keyboard only where one is drawn on the screen")
    func everyArea() {
        let board = PowerBoard.read(.standard, hasHaptics: true, hasKeyboard: true)
        #expect(board.rows.map(\.area) == PowerArea.Group.allCases.flatMap(\.areas))
        #expect(board.sections.map(\.title) == PowerArea.Group.allCases.map(\.title))
        let deskbound = PowerBoard.read(.standard, hasHaptics: false, hasKeyboard: false)
        #expect(deskbound.rows.map(\.area) == board.rows.map(\.area).filter { $0 != .touch && $0 != .keys })
    }

    @Test("a row stands where its area stands, and only an area with a strength offers one")
    func rows() throws {
        var setting = PowerSetting.standard
        setting[.window].isOn = false
        setting[.lists].strength = 0.45
        let board = PowerBoard.read(setting, hasHaptics: true, hasKeyboard: true)
        for row in board.rows {
            #expect(row.isOn == setting[row.area].isOn && (row.strength != nil) == row.area.isGraded, "\(row.area)")
        }
        let lists = try #require(board.rows.first { $0.area == .lists })
        #expect(lists.strength == 0.45 && lists.style == nil)
        #expect(PowerBoard.share(0.45, locale: Locale(identifier: "en_US")) == "45%")
        #expect(PowerBoard.share(2, locale: Locale(identifier: "en_US")) == "200%")
    }

    @Test("the page says which preset is worn, and that nothing has changed until something has")
    func standing() {
        #expect(PowerBoard.read(.standard, hasHaptics: true, hasKeyboard: true).preset == .standard)
        #expect(!PowerBoard.read(.standard, hasHaptics: true, hasKeyboard: true).isChanged)
        #expect(PowerBoard.Words.standing(.standard) == PowerPreset.standard.title)
        for preset in PowerPreset.allCases {
            let board = PowerBoard.read(preset.applied(to: .standard), hasHaptics: true, hasKeyboard: true)
            #expect(board.preset == preset && board.isChanged == (preset != .standard))
        }
        var mine = PowerSetting.standard
        mine[.send].strength = 1.7
        #expect(PowerBoard.read(mine, hasHaptics: true, hasKeyboard: true).preset == nil && PowerBoard.Words.standing(mine) == PowerBoard.Words.custom)
        mine.isOn = false
        #expect(PowerBoard.Words.standing(mine) == PowerBoard.Words.off && !PowerBoard.read(mine, hasHaptics: true, hasKeyboard: true).isOn)
    }

    @Test("one style is worn everywhere, or the page says that areas wear their own")
    func styles() throws {
        #expect(PowerBoard.read(.standard, hasHaptics: true, hasKeyboard: true).style == PowerStyle.standard.id)
        #expect(PowerBoard.read(.standard, hasHaptics: true, hasKeyboard: true).hasStyles == (PowerStyle.all.count > 1))
        let unknown = PowerSetting(style: PowerStyle.ID(rawValue: "from a later version"))
        #expect(PowerBoard.read(unknown, hasHaptics: true, hasKeyboard: true).style == PowerStyle.standard.id)
        let styles = PowerStyle.all + [.runes], other = PowerStyle.runes
        var mixed = PowerSetting.standard
        mixed[.box].style = other.id
        let board = PowerBoard.read(mixed, hasHaptics: true, hasKeyboard: true, styles: styles)
        let box = try #require(board.rows.first { $0.area == .box })
        #expect(board.hasStyles && board.styles == styles && board.style == nil && box.style == other.id)
        #expect(PowerBoard.Words.standing(mixed, styles: styles) == PowerBoard.Words.custom)
        mixed.wear(other.id)
        #expect(PowerBoard.read(mixed, hasHaptics: true, hasKeyboard: true, styles: styles).style == other.id)
        #expect(PowerBoard.Words.standing(mixed, styles: styles).hasPrefix(other.name), "with a choice of styles the row says which")
        #expect(PowerBoard.dressed(in: other).title(.one) == other.title(.one), "a card wears its style before anybody has chosen it")
    }

    @Test("a slider let go near as drawn comes to rest there, and nowhere else")
    func settling() {
        for area in PowerArea.allCases where area.isGraded {
            let drawn = PowerSetting.shipped(area).strength
            #expect(PowerBoard.settled(drawn + 0.03, in: area) == drawn && PowerBoard.settled(drawn - 0.03, in: area) == drawn)
            #expect(PowerBoard.settled(drawn - 0.2, in: area) == drawn - 0.2, "\(area)")
        }
    }

    @Test("a control let go plays what it turned: the pick, the send or the sound, and an area on the stage plays nothing")
    func trials() throws {
        for area in PowerArea.allCases {
            var setting = PowerSetting.standard
            setting[.sound].isOn = true
            let whole = Power(setting)
            setting[area].isOn = false
            let without = Power(setting)
            let sent = whole.moment(from: .rest, to: .top) != without.moment(from: .rest, to: .top)
            let picked =
                whole.shift(from: .rest, to: .top, moved: true) != without.shift(from: .rest, to: .top, moved: true)
                || whole.backlight(.top) != without.backlight(.top)
            switch area.trial {
            case .send: #expect(sent, "\(area)")
            case .pick: #expect(picked, "\(area)")
            case .hear: #expect(sent && picked)
            case nil: #expect(!sent && !picked, "\(area) changes what is played and should play it")
            }
        }
    }

    @Test("every word on the page is said")
    func words() {
        typealias Words = PowerBoard.Words
        let said = [
            Words.title, Words.summary, Words.switchTitle, Words.switchDetail, Words.stage, Words.send, Words.style,
            Words.strength, Words.volume, Words.custom, Words.everywhere, Words.hear, Words.playing, Words.reset,
            Words.soundNote, Words.ringSwitch, Words.stillNote, Words.off,
        ]
        #expect(said.allSatisfy { !$0.isEmpty } && Set(said).count == said.count)
        #expect(PowerTier.allCases.allSatisfy { PowerBoard.crest($0).tier == $0 })
        #expect(PowerBoard.levels.map(\.tier) == PowerTier.lit && FacePose.read(PowerBoard.working) == .working)
        #expect(PowerStyle.all.allSatisfy { PowerBoard.dressed(in: $0).wear(.lists).style == $0 })
    }
}
