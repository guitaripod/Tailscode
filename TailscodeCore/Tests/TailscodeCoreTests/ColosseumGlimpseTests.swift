import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// The Colosseum through a small window among other things: the bar of a phone's Home and the portal in a side bar.
@Suite("Colosseum through a small window")
struct ColosseumGlimpseTests {
    static let windows: [(name: String, screen: ColosseumScreen)] = [
        ("bar", ColosseumScreen(width: 338, height: 44, scale: 3, insets: .init(left: 10, right: 10), isGlimpse: true)),
        ("bar of a small phone", ColosseumScreen(width: 262, height: 36, scale: 2, insets: .init(left: 10, right: 10), isGlimpse: true)),
        ("bar beside other buttons", ColosseumScreen(width: 170, height: 44, scale: 3, insets: .init(left: 10, right: 10), isGlimpse: true)),
        ("bar of a phone on its side", ColosseumScreen(width: 700, height: 44, scale: 3, insets: .init(left: 10, right: 10), isGlimpse: true)),
        ("bar of a small phone on its side", ColosseumScreen(width: 520, height: 30, scale: 2, insets: .init(left: 10, right: 10), isGlimpse: true)),
        ("portal", ColosseumScreen(width: 338, height: 272, scale: 3, insets: .init(top: 130, bottom: 40), isGlimpse: true)),
        ("iPad's portal", ColosseumScreen(width: 320, height: 256, scale: 2, insets: .init(top: 122, bottom: 40), isGlimpse: true)),
        ("portal of a phone on its side", ColosseumScreen(width: 399, height: 158, scale: 3, insets: .init(top: 82, bottom: 40), isGlimpse: true)),
    ]

    private static func screen(_ name: String) -> ColosseumScreen { windows.first { $0.name == name }!.screen }

    @Test("everybody stands whole in the window, on ground without a gap, over the words under it", arguments: windows.map(\.name))
    func everybodyIsSeen(name: String) {
        let screen = Self.screen(name), foot = screen.height - screen.insets.bottom
        for count in 0...ColosseumLayout.glimpsed(screen) {
            let layout = ColosseumLayout.make(screen: screen, slots: Array(0..<count))
            #expect(layout.isles.count == max(1, count) && layout.isCamp == (count == 0))
            for isle in layout.isles {
                #expect(isle.home.y - isle.size >= screen.insets.top - 0.5, "\(count): a head is cut off")
                #expect(isle.home.y <= foot && isle.slab.y < foot, "\(count): the ground lies under the words")
                #expect(isle.home.x - isle.size * 0.5 >= screen.insets.left - 0.5 && isle.home.x + isle.size * 0.5 <= screen.width - screen.insets.right + 0.5)
                #expect(isle.plate.y >= screen.height, "a plate nobody can read shows")
                #expect(isle.size >= 12, "\(count): \(isle.size)")
            }
            for (one, next) in zip(layout.isles, layout.isles.dropFirst()) { #expect(one.slab.maxX >= next.slab.x, "\(count): a gap in the ground") }
            #expect(layout.isles[0].slab.x <= screen.insets.left && layout.isles[layout.isles.count - 1].slab.maxX >= screen.width - screen.insets.right)
        }
    }

    @Test("a window squeezed to nothing on its way to another size grows no plant, and never asks where one stands")
    func aSqueezedWindow() {
        let files = (0..<20).map { WallFile(name: "file\($0).swift", added: 40 * $0, removed: $0) }
        let wide = ColosseumLayout.make(screen: Self.screen("bar"), slots: [0]).isles[0]
        var isBare = false
        for width in stride(from: 1.0, through: 420, by: 1) {
            for height in [1.0, 12, 30, 44, 154] {
                let screen = ColosseumScreen(width: width, height: height, scale: 3, insets: .init(left: 10, right: 10), isGlimpse: true)
                for count in 1...6 {
                    for isle in ColosseumLayout.make(screen: screen, slots: Array(0..<count)).isles {
                        for room in [ColosseumGarden.room(on: isle), ColosseumGarden.room(on: wide)] {
                            var garden = ColosseumGarden(), grower = ColosseumGrower(isle: isle, scale: 3, epoch: 0, now: 9)
                            _ = garden.read(files, room: room, at: 0, grown: true)
                            let stems = grower.quads(garden).stems
                            if isle.beds.isEmpty { isBare = true }
                            #expect(stems.isEmpty == isle.beds.isEmpty, "\(width)x\(height), \(count)")
                        }
                    }
                }
            }
        }
        #expect(isBare, "no window here was too small for a garden")
    }

    @Test("there is nothing to press and hardly a word, whatever goes on", arguments: windows.map(\.name))
    func nothingIsReadOrPressed(name: String) {
        let screen = Self.screen(name)
        for (scene, wall) in AgentDemo.wallScenes(now: ColosseumGlass.day) {
            let composer = ColosseumComposer(scribe: CountingScribe())
            let page = composer.compose(.of(wall, on: screen, hour: AgentDemo.hour(now: ColosseumGlass.day)), at: 0)
            #expect(page.controls.isEmpty && page.inscriptions.isEmpty, "\(scene)")
            #expect(page.wall.tiles.count == min(wall.tiles.count, ColosseumLayout.glimpsed(screen)), "\(scene)")
            #expect((screen.width >= 200 && !screen.isStrip) || page.callouts.isEmpty, "\(scene)")
            let raid = composer.raid(.of(wall, on: screen), bosses: [.regression], at: 1)
            #expect(raid.controls.isEmpty && raid.inscriptions.isEmpty && raid.callouts.isEmpty, "\(scene), the raid")
        }
    }

    @Test("a raid in a bar stands in one line from its near end to the boss, whole and apart from one another", arguments: windows.map(\.name).filter { $0.hasPrefix("bar") })
    func aRaidInABar(name: String) {
        let screen = Self.screen(name), scale = Float(screen.scale)
        #expect(screen.isStrip)
        for count in 1...ColosseumLayout.glimpsed(screen) {
            let sight = RaidSight.make(ColosseumLayout.raid(screen: screen, slots: Array(0..<count))), boss = sight.camera.sees(RaidPlace())
            let feet = (0..<count).map { sight.camera.sees(sight.field.hero($0, of: count)) }
            #expect(feet.allSatisfy { $0.x > 0 && $0.x < boss.x && $0.y > 0 && $0.y <= Float(screen.height) * scale }, "\(count): \(feet.map(\.x)), \(boss.x)")
            for (one, next) in zip(feet, feet.dropFirst()) { #expect(next.x - one.x > 10 * scale, "\(count): two on one spot") }
            #expect(sight.life.maxY <= screen.height && sight.life.x >= screen.height / 2 - 0.5, "the bar of its life runs into the round of the button")
        }
        #expect(!Self.screen("portal").isStrip && !Self.screen("iPad's portal").isStrip)
    }

    @Test("whoever waits for the person is never left out, and nobody makes way for one there is no more to see of")
    func whoIsShown() throws {
        let now = ColosseumGlass.day, screen = Self.screen("bar beside other buttons"), most = ColosseumLayout.glimpsed(screen)
        let wall = AgentDemo.colosseumWall(now: now, beat: 0, agents: 6)
        let atWork = wall.tiles.filter { !$0.state.isNeedsYou }
        #expect(atWork.count > most)
        let composer = ColosseumComposer(scribe: CountingScribe())
        func shown(_ tiles: [WallTile], at time: Double) -> [String] {
            var next = wall
            next.tiles = tiles
            return composer.compose(.of(next, on: screen), at: time).wall.tiles.map(\.id)
        }
        let first = Set(shown(atWork, at: 0))
        #expect(first.count == most)
        #expect(Set(shown(atWork.reversed(), at: 1)) == first, "the order they are listed in puts nobody out")
        let waiting = try #require((0..<60).lazy.flatMap { AgentDemo.colosseumWall(now: now, beat: $0, agents: 6).tiles }.first { $0.state.isNeedsYou })
        let others = atWork.filter { $0.id != waiting.id }
        #expect(shown(others + [waiting], at: 2).contains(waiting.id))
    }

    private func reading(_ beat: Int, agents: Int, room: ColosseumRoom, screen: ColosseumScreen) -> ColosseumReading {
        let now = ColosseumGlass.day.addingTimeInterval(Double(beat))
        var style = ColosseumStyle.standard
        style.room = room
        style.dimAfter = nil
        return ColosseumReading(
            wall: AgentDemo.colosseumWall(now: now, beat: beat, agents: agents), hour: nil, theme: .farReach, screen: screen, style: style, now: now)
    }

    @Test("with nobody in it the fire burns for a glance and then stands still, until somebody comes", arguments: ColosseumRoom.allCases)
    func emptyRests(_ room: ColosseumRoom) {
        let screen = Self.screen("bar beside other buttons"), world = ColosseumWorld(scribe: CountingScribe(), ledger: RaidLedger(), isPatient: true)
        var paces: [Double: ColosseumPace] = [:]
        for n in 0..<900 {
            let time = Double(n) / 30
            if n % 30 == 0 { world.read(reading(n / 30, agents: 0, room: room, screen: screen), at: time) }
            paces[time] = world.draw(at: time) { _ in }
        }
        #expect(paces[6] == .calm && paces[29] == .still, "\(String(describing: paces[6])), \(String(describing: paces[29]))")
        world.read(reading(30, agents: 3, room: room, screen: screen), at: 30)
        var woken: ColosseumPace?
        for n in 0..<30 { woken = world.draw(at: 30 + Double(n) / 30) { _ in } }
        #expect(woken == .full || woken == .steady)
    }

    @Test("a raid that went on somewhere else is taken up where it stands by now")
    func raidIsTakenUp() {
        let ledger = RaidLedger(), screen = Self.screen("portal")
        let world = ColosseumWorld(scribe: CountingScribe(), ledger: ledger, isPatient: true)
        func go(from: Int, to: Int) {
            for n in from..<to {
                if n % 30 == 0 { world.read(reading(n / 30, agents: 4, room: .raid, screen: screen), at: Double(n) / 30) }
                _ = world.draw(at: Double(n) / 30) { _ in }
            }
        }
        go(from: 0, to: 300)
        #expect(ledger.record.boss == .regression)
        ledger.set(.legacy, life: 0.4)
        world.rejoin()
        go(from: 300, to: 420)
        #expect(ledger.record.boss == .legacy && ledger.record.life < 0.45, "\(ledger.record)")
    }

    @Test("a camp takes up what was fought elsewhere too, and one nothing happened to stays as it is")
    func campIsTakenUp() {
        let ledger = RaidLedger(), screen = Self.screen("portal")
        let world = ColosseumWorld(scribe: CountingScribe(), ledger: ledger, isPatient: true)
        var paces: [ColosseumPace?] = []
        func go(from: Int, to: Int, agents: Int) {
            for n in from..<to {
                if n % 30 == 0 { world.read(reading(n / 30, agents: agents, room: .raid, screen: screen), at: Double(n) / 30) }
                paces.append(world.draw(at: Double(n) / 30) { _ in })
            }
        }
        go(from: 0, to: 600, agents: 0)
        #expect(paces.last == .still)
        world.rejoin()
        go(from: 600, to: 610, agents: 0)
        #expect(paces.last == .still, "a camp nothing happened to was entered anew")
        ledger.set(.legacy, life: 0.4)
        world.rejoin()
        go(from: 610, to: 640, agents: 0)
        #expect(world.cast.first == .legacy)
        go(from: 640, to: 900, agents: 4)
        #expect(ledger.record.boss == .legacy && ledger.record.life < 0.45, "\(ledger.record)")
    }

    @Test("a camp the army left in the middle of a fight stands where the fight stood")
    func campAfterAFightIsNotBehind() {
        let ledger = RaidLedger(), screen = Self.screen("portal")
        let world = ColosseumWorld(scribe: CountingScribe(), ledger: ledger, isPatient: true)
        var last: ColosseumPace?
        func go(from: Int, to: Int, agents: Int) {
            for n in from..<to {
                if n % 30 == 0 { world.read(reading(n / 30, agents: agents, room: .raid, screen: screen), at: Double(n) / 30) }
                last = world.draw(at: Double(n) / 30) { _ in }
            }
        }
        go(from: 0, to: 900, agents: 4)
        go(from: 900, to: 2700, agents: 0)
        #expect(last == .still)
        world.rejoin()
        go(from: 2700, to: 2705, agents: 0)
        #expect(last == .still, "\(ledger.record)")
    }
}
