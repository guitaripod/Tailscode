import Foundation
import Testing

@testable import TailscodeCore

/// The row of levels on a phone's keyboard: which keys it has, that they stand where the keyboard's own
/// would, and what a finger on them means.
@Suite("The levels on the keyboard")
struct PowerDeckTests {
    private static let claude = ["max", "low", "xhigh", "medium", "high", Ultracode.effortLevel]
    private static let build = PowerDeckLayout.Build(
        height: 48, key: 37, top: 6, margin: 6.67, gap: 6.33, corner: 27, keyCorner: 8)
    private static let widths = [320.0, 375, 402, 420, 440, 744, 834, 1194, 1366]

    @Test("a key for every level the model takes, cold to hot, and the agent on the one in force")
    func keys() throws {
        let deck = try #require(PowerDeck.read(options: Self.claude, effort: "XHIGH"))
        #expect(deck.keys.map(\.level) == ["low", "medium", "high", "xhigh", "max", Ultracode.effortLevel])
        #expect(deck.keys.map(\.tier) == [.rest, .one, .two, .three, .four, .five])
        #expect(deck.keys.last?.word == "ultra" && deck.keys.dropLast().allSatisfy { $0.word == $0.level })
        #expect(deck.lit == 3 && deck.tier == .three)
        #expect(deck.keys.allSatisfy { !$0.meaning.isEmpty })
    }

    @Test("no key is lit while the server decides, nor for a level the model does not take")
    func unlit() throws {
        for effort in [nil, "minimal", ""] as [String?] {
            let deck = try #require(PowerDeck.read(options: Self.claude, effort: effort))
            #expect(deck.lit == nil && deck.tier == .rest)
        }
    }

    @Test("the power summoned by a word moves the agent to its key for as long as the word stands, where there is one")
    func summoned() throws {
        #expect(PowerDeck.read(options: Self.claude, effort: "high", summoned: true)?.tier == .top)
        #expect(PowerDeck.read(options: Self.claude, effort: "high", summoned: false)?.tier == .two)
        #expect(PowerDeck.read(options: ["low", "high"], effort: "high", summoned: true)?.lit == 1)
    }

    @Test("there is no row where there is nothing to choose between, or too much for one")
    func none() {
        #expect(PowerDeck.read(options: [], effort: "high") == nil)
        #expect(PowerDeck.read(options: ["high", "High"], effort: "high") == nil)
        #expect(PowerDeck.read(options: (1...9).map { "\($0)000" }, effort: nil) == nil)
        #expect(PowerDeck.read(options: ["low", "high"], effort: nil)?.keys.count == 2)
    }

    @Test("the stage stands at every tier it offers")
    func stage() throws {
        for tier in PowerTier.lit { #expect(try #require(PowerDeck.stage(at: tier)).tier == tier) }
    }

    @Test("the keys fill the keyboard's width by its own margins and gaps, at every size")
    func layout() {
        for width in Self.widths {
            for count in 2...8 {
                let layout = PowerDeckLayout(width: width, count: count, build: Self.build)
                #expect(layout.keys.count == count)
                #expect(abs((layout.keys.first?.x ?? 0) - 6.67) < 1e-9 && abs((layout.keys.last?.maxX ?? 0) - (width - 6.67)) < 1e-9)
                for (key, next) in zip(layout.keys, layout.keys.dropFirst()) {
                    #expect(abs(next.x - key.maxX - 6.33) < 1e-9 && abs(next.width - key.width) < 1e-9)
                }
                #expect(layout.keys.allSatisfy { $0.width >= 28 && $0.y >= 0 && $0.maxY <= 48 })
            }
        }
    }

    @Test("a key in the deck's corner is rounded with it, and every other corner is a key's own")
    func corners() {
        let layout = PowerDeckLayout(width: 420, count: 6, build: Self.build)
        #expect(layout.corners(0) == (20.33, 8, 8, 8) || abs(layout.corners(0).0 - 20.33) < 1e-9)
        #expect(abs(layout.corners(5).1 - 20.33) < 1e-9 && layout.corners(5).0 == 8)
        for index in 1..<5 { #expect(layout.corners(index) == (8, 8, 8, 8)) }
        let flat = PowerDeckLayout(
            width: 375, count: 6,
            build: PowerDeckLayout.Build(height: 44, key: 36, top: 5, margin: 3, gap: 6, corner: 0, keyCorner: 5))
        #expect(flat.corners(0) == (5, 5, 5, 5) && flat.corners(5) == (5, 5, 5, 5))
    }

    @Test("a finger keeps the key it is on until it is clearly on another, either way round")
    func finger() throws {
        for isMirrored in [false, true] {
            let layout = PowerDeckLayout(width: 420, count: 6, build: Self.build, rightToLeft: isMirrored)
            for index in layout.keys.indices {
                #expect(layout.key(at: layout.keys[index].midX, held: nil) == index)
                #expect(layout.key(at: layout.keys[index].midX, held: (index + 3) % 6) == index)
            }
            let edge = (layout.keys[2].midX + layout.keys[3].midX) / 2
            let toward: Double = isMirrored ? -1 : 1
            #expect(layout.key(at: edge + 2 * toward, held: 2) == 2 && layout.key(at: edge - 2 * toward, held: 3) == 3)
            #expect(layout.key(at: edge + 12 * toward, held: 2) == 3 && layout.key(at: edge - 12 * toward, held: 3) == 2)
            #expect(layout.key(at: -40, held: nil) == (isMirrored ? 5 : 0) && layout.key(at: 900, held: nil) == (isMirrored ? 0 : 5))
        }
        #expect(PowerDeckLayout(width: 420, count: 0, build: Self.build).key(at: 10, held: nil) == nil)
    }

    @Test("a finger well above the row or down among the letters has chosen nothing")
    func leaving() {
        let layout = PowerDeckLayout(width: 420, count: 6, build: Self.build)
        #expect(!layout.isLeft(at: 20) && !layout.isLeft(at: -60) && !layout.isLeft(at: 110))
        #expect(layout.isLeft(at: -80) && layout.isLeft(at: 130))
    }

    @Test("a tap is over before its level is taken under the finger, and a finger that slides is given one on every key it stops on")
    func rests() {
        #expect((0.15...0.25).contains(PowerDeck.rest(isFirst: true)))
        #expect(PowerDeck.rest(isFirst: false) < 0.08)
    }

    @Test("an agent let go of before the blow of its level has landed comes down with it and strikes none of its own")
    func alights() {
        let late = PowerPress.step(to: .three, lands: 0.3)
        #expect(late.lands == 0.3 && !late.breaks && late.jolt == nil && late.tier == .three)
        #expect(PowerPress.step(to: .three).lands == 0)
    }

    @Test("a balloon stands over its key, wider than it, and never off the keyboard")
    func balloon() {
        for width in Self.widths {
            for count in 2...8 {
                let layout = PowerDeckLayout(width: width, count: count, build: Self.build)
                for index in layout.keys.indices {
                    let key = layout.keys[index], balloon = layout.balloon(index)
                    #expect(balloon.x >= 3 - 1e-9 && balloon.maxX <= width - 3 + 1e-9)
                    #expect(balloon.x <= key.x && balloon.maxX >= key.maxX && balloon.maxY < key.y)
                }
            }
        }
    }

    @Test("the light is drawn in while the power gathers, thrown wide on the blow and home again")
    func swell() {
        for lands in [0, 0.24, 0.55] {
            #expect(PowerBacklight.swell(at: 0, lands: lands) == (1, 1))
            #expect(PowerBacklight.swell(at: lands + PowerBacklight.settle, lands: lands) == (1, 1))
            let blow = PowerBacklight.swell(at: lands + 0.05, lands: lands)
            #expect(abs(blow.reach - 1.4) < 0.01 && abs(blow.light - 1.6) < 0.01)
            if lands > 0 { #expect(PowerBacklight.swell(at: lands - 0.001, lands: lands).reach < 0.5) }
            let path = stride(from: 0.0, through: lands + PowerBacklight.settle, by: 1.0 / 240).map { PowerBacklight.swell(at: $0, lands: lands) }
            #expect(zip(path, path.dropFirst()).allSatisfy { abs($1.reach - $0.reach) < 0.12 }, "nothing jumps but the blow, and that in three frames")
        }
    }

    @Test("a level picked on a key sets the box's light going from the edge over that key")
    func origin() throws {
        let loop = EdgeLoop(width: 380, height: 90, radius: 22)
        for x in [30.0, 100, 190, 250, 350] {
            let share = loop.share(atBottom: x), place = loop.point(at: share)
            #expect(abs(place.x - x) < 1e-6 && abs(place.y - 90) < 1e-6)
        }
        #expect(abs(loop.point(at: loop.share(atBottom: 0)).x - 22) < 1e-6 && abs(loop.point(at: loop.share(atBottom: 999)).x - 358) < 1e-6)
        let climb = try #require(Power.standard.shift(from: .rest, to: .two, moved: true)).picked(at: 0.9)
        let fall = try #require(Power.standard.shift(from: .two, to: .rest, moved: true)).picked(at: 0.9)
        #expect(climb.origin == 0.9 && abs(fall.origin - 0.4) < 1e-9)
    }

    @Test("with the keyboard turned off a level picked there still lands, and lights nothing")
    func off() throws {
        var setting = PowerSetting.standard
        setting[.keys].isOn = false
        let power = Power(setting)
        #expect(PowerTier.allCases.allSatisfy { power.backlight($0) == nil })
        let press = power.press(from: .rest, to: .three, moved: true)
        #expect(!press.breaks && press.lands == 0 && press.quake == nil && press.way == .up)
        #expect(power.press(from: .two, to: .two, moved: false).way == .across)
    }
}
