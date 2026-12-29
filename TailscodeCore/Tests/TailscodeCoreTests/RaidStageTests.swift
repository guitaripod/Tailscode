import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// How a raid is set on every screen, and how whoever comes and goes is met in it.
@Suite("Raid stage")
struct RaidStageTests {
    private static func wall(_ agents: Int, from first: Int = 0, helpers: Int = 0) -> @Sendable (_ beat: Int, _ previous: AgentWall?) -> AgentWall {
        { beat, previous in
            guard beat >= first else { return .empty }
            let now = ColosseumGlass.day.addingTimeInterval(Double(beat) * AgentDemo.colosseumBeat)
            return AgentDemo.colosseumWall(now: now, beat: beat - first, agents: agents, helpers: helpers, previous: previous?.tiles.isEmpty ?? true ? nil : previous)
        }
    }

    private func page(_ screen: ColosseumScreen, agents: Int, helpers: Int = 0) -> ColosseumPage {
        let now = ColosseumGlass.day, wall = agents == 0 ? AgentWall.empty : AgentDemo.colosseumWall(now: now, beat: 3, agents: agents, helpers: helpers, previous: nil)
        return ColosseumComposer(scribe: CountingScribe()).raid(.of(wall, on: screen, style: .standard, now: now), bosses: [.regression, .creep], at: 0)
    }

    @Test("one that knelt under its seal breaks out of it where it stands")
    func sealedOneWakes() {
        var run = RaidRun(.sudo), woke = false, knelt = false
        run.wall = Self.wall(4, from: 3)
        run.go(30, rate: 30) {
            if $0.battle.stage == .camp { knelt = true }
            if $0.battle.stage == .entering { woke = $0.battle.isWoken }
        }
        #expect(knelt && woke && run.battle.stage == .fighting)
    }

    @Test("one that nobody has seen comes in, and one that was hurt fights on at once")
    func firstSight() {
        var fresh = RaidRun(.sudo), stages: [RaidBattle.Stage] = []
        fresh.go(3, rate: 30) { stages.append($0.battle.stage) }
        #expect(stages.first == .entering && !fresh.battle.isWoken)
        var hurt = RaidRun(.sudo, life: 0.5)
        hurt.go(3, rate: 30) { #expect($0.battle.stage == .fighting) }
        #expect(hurt.battle.life <= 0.5 && hurt.battle.phase == 1)
    }

    @Test("what was done stands still once it is read out")
    func spoilsStand() {
        var run = RaidRun(.loop, life: 0.06), read: RaidSpoils?
        run.go(90, rate: 30) {
            guard $0.battle.stage == .spoils else { return }
            if read == nil { read = $0.battle.spoils }
            #expect($0.battle.spoils == read)
        }
        #expect(read != nil)
    }

    @Test("who leaves is let go of and who comes is let in, however fast", arguments: [1, 2, 3, 5, 8, 12])
    func armyChanges(_ most: Int) {
        var run = RaidRun(.panic)
        run.wall = { beat, previous in
            let count = beat % 7 == 6 ? 0 : 1 + (beat * 5) % most
            guard count > 0 else { return .empty }
            let now = ColosseumGlass.day.addingTimeInterval(Double(beat) * AgentDemo.colosseumBeat)
            return AgentDemo.colosseumWall(now: now, beat: beat, agents: count, helpers: (beat % 3) * 9, previous: previous)
        }
        run.go(60, rate: 20, paints: true) {
            let here = $0.battle.heroes.filter { $0.leaving == nil }
            #expect(here.count == Set(here.map(\.id)).count && here.count <= most + 1)
            #expect($0.battle.heroes.allSatisfy { $0.place.x.isFinite && $0.place.z.isFinite })
        }
    }

    @Test("the plates stand at the foot, apart, and leave the fight its room", arguments: ColosseumGlass.all.map(\.screen))
    func platesLeaveRoom(_ screen: ColosseumScreen) {
        for agents in [0, 1, 2, 3, 4, 6, 9, 12] {
            let layout = ColosseumLayout.raid(screen: screen, slots: Array(0..<agents)), sight = RaidSight.make(layout)
            let safe = ColosseumRect(
                x: screen.insets.left, y: screen.insets.top, width: screen.width - screen.insets.left - screen.insets.right,
                height: screen.height - screen.insets.top - screen.insets.bottom)
            for isle in layout.isles {
                #expect(isle.cell.x >= safe.x - 0.5 && isle.cell.maxX <= safe.maxX + 0.5 && isle.cell.maxY <= safe.maxY + 0.5, "\(agents) on \(screen.width)x\(screen.height)")
                for other in layout.isles where other.slot > isle.slot {
                    let apart = isle.cell.maxX <= other.cell.x + 0.5 || other.cell.maxX <= isle.cell.x + 0.5 || isle.cell.maxY <= other.cell.y + 0.5 || other.cell.maxY <= isle.cell.y + 0.5
                    #expect(apart)
                }
            }
            #expect(sight.stage.height >= safe.height * 0.26, "\(agents) on \(screen.width)x\(screen.height) leaves \(Int(sight.stage.height)) of \(Int(safe.height))")
            #expect(sight.life.x >= safe.x - 0.5 && sight.life.maxX <= safe.maxX + 0.5)
            guard agents > 0 else { continue }
            let floor = Float((layout.shore ?? safe.maxY) * screen.scale)
            for n in 0..<agents {
                let feet = sight.camera.sees(sight.field.hero(n, of: agents))
                #expect(feet.x >= Float(safe.x * screen.scale) && feet.x <= Float(safe.maxX * screen.scale), "hero \(n) of \(agents) at \(Int(feet.x)) on \(screen.width)x\(screen.height)")
                #expect(feet.y <= floor + Float(10 * screen.scale), "hero \(n) of \(agents) stands in the plates on \(screen.width)x\(screen.height)")
            }
            let boss = sight.camera.sees(RaidPlace()), top = sight.camera.sees(RaidPlace(0, 4.8, 0))
            #expect(boss.y < floor && top.y > Float(screen.insets.top * screen.scale))
        }
    }

    @Test("a page of a raid has its corner in order and a way into every chat", arguments: ColosseumGlass.all.map(\.screen))
    func pagesHaveTheirWays(_ screen: ColosseumScreen) {
        for agents in [0, 1, 5] {
            let page = page(screen, agents: agents)
            let corner = page.controls.filter { $0.kind.isTool }
            #expect(corner.count == screen.tools.count)
            for control in page.controls { #expect(control.rect.maxX <= screen.width + 0.5 && control.rect.x >= -0.5 && control.rect.width > 0) }
            #expect(Set(page.controls.filter { !$0.kind.isTool }.map(\.agent)).count >= agents)
        }
    }

    @Test("the corner has the way to the next room, and the speaker only where there is something to hear")
    func corners() {
        #expect(ColosseumControl.Kind.corner(of: .board, sound: .standard, own: [.more, .close]) == [.room(.hunt), .more, .close])
        #expect(ColosseumControl.Kind.corner(of: .raid, sound: nil, own: [.close]) == [.room(.board), .close])
        #expect(ColosseumControl.Kind.corner(of: .hunt, sound: .standard, own: [.close]) == [.room(.raid), .close])
        #expect(ColosseumControl.Kind.corner(of: .raid, sound: .standard, own: [.close]).count == 3)
    }

    @Test("a style kept before there were three rooms opens the hunt, and a room chosen since is kept with it")
    func roomsAreKept() throws {
        var style = ColosseumStyle.standard
        style.room = .raid
        let data = try JSONEncoder().encode(style)
        #expect(try JSONDecoder().decode(ColosseumStyle.self, from: data).room == .raid)
        #expect(try JSONDecoder().decode(ColosseumStyle.self, from: Data(#"{"fight":"calm","room":"attic","rooms":3}"#.utf8)).room == .hunt)
        #expect(try JSONDecoder().decode(ColosseumStyle.self, from: Data(#"{"fight":"calm"}"#.utf8)).room == .hunt)
        #expect(try JSONDecoder().decode(ColosseumStyle.self, from: Data(#"{"fight":"calm","room":"board"}"#.utf8)).room == .hunt)
        #expect(try JSONDecoder().decode(ColosseumStyle.self, from: Data(#"{"fight":"calm","room":"board","rooms":3}"#.utf8)).room == .board)
    }

    @Test("an empty raid's plate is as tall as what is on it")
    func campFits() {
        let page = page(ColosseumGlass.all[0].screen, agents: 0), plate = page.layout.isles[0].plate
        #expect(plate.height < 140 && plate.height >= 40 && page.layout.shore == plate.y)
    }

    @Test("wherever the camera goes, the bowl it looks at is painted", arguments: ColosseumGlass.all.map(\.screen))
    func bowlIsWhole(_ screen: ColosseumScreen) {
        var most = 0.0
        for agents in [1, 3, 6, 9] {
            for asks in [0.0, 150, 260, 420] {
                let layout = ColosseumLayout.raid(screen: screen, slots: Array(0..<agents), asks: asks > 0 ? (agents - 1, asks, 0, false) : nil)
                for crowd: Float in [0, 0.4, 1] {
                    let sight = RaidSight.make(layout, crowd: crowd)
                    for zoom: Float in [0.95, 0.97, 1.16] {
                        for yaw: Float in [-0.4, -0.1, 0, 0.1, 0.4] {
                            for high: Float in [-1.6, -0.5, 0, 0.5, 1.6] {
                                for away: Float in [0, Float(sight.taken), 0.6] {
                                    var lens = RaidLens()
                                    lens.go(zoom: zoom, yaw: yaw, high: high, toward: zoom > 1 ? 1 : 0, away: away, pace: 2, at: 0)
                                    let part = sight.seen(from: sight.placed(lens, from: sight.camera, tall: 4.8))
                                    #expect(part.x >= 0 && part.y >= 0 && part.x + part.z <= 1, "\(part) at \(zoom) \(yaw) \(high) \(away) on \(screen.width)x\(screen.height)")
                                }
                            }
                        }
                    }
                    let cost = Double(sight.bowl.z * sight.bowl.w) / (screen.width * screen.height * screen.scale * screen.scale)
                    most = max(most, cost)
                }
            }
        }
        #expect(most < 4.6, "\(most) times the screen on \(screen.width)x\(screen.height)")
    }

    @Test("an army of any size is put somewhere it can be seen", arguments: [1, 5, 24, 60, 240])
    func soldiersStand(_ count: Int) {
        for glass in ColosseumGlass.all {
            let sight = RaidSight.make(ColosseumLayout.raid(screen: glass.screen, slots: Array(0..<4)), crowd: RaidSight.crowd(count, was: 0))
            for n in 0..<count {
                let place = sight.field.soldier(n, of: count), seen = sight.camera.sees(place)
                #expect(seen.x > -40 && seen.x < sight.camera.size.x + 40 && place.z > 0.8 && place.z < sight.field.back + 0.8, "soldier \(n) of \(count) on \(glass.name)")
            }
        }
    }

    @Test("a few soldiers more or less leave the camera where it is")
    func crowdsHold() {
        var crowd: Float = 0, turns = 0
        for count in [0, 3, 2, 3, 2, 4, 9, 10, 9, 10, 8, 7, 10, 40, 31, 33, 25] {
            let next = RaidSight.crowd(count, was: crowd)
            if next != crowd { turns += 1 }
            crowd = next
        }
        #expect(turns == 3 && crowd == 1)
        #expect(RaidSight.crowd(0, was: 1) == 0)
    }

    @Test("a GPU that is behind the times draws the fight smaller and the words as fine as ever")
    func fightIsLifted() throws {
        var run = RaidRun(.regression)
        run.painter.budget = 1_250_000
        run.go(6, rate: 20, paints: true)
        let frame = run.painter.frame, screen = RaidRun.screen
        let fight = try #require(frame.targets.first { $0.texture == .fight })
        #expect(fight.width * fight.height <= 1_250_000 && fight.width > screen.pixelWidth / 2)
        let last = try #require(frame.passes.last)
        #expect(last.target == ColosseumTexture.frame.rawValue && frame.width == screen.pixelWidth)
        let programs = frame.batches[Int(last.first)..<Int(last.first + last.count)].map(\.program)
        #expect(programs.first == ColosseumProgram.lift.rawValue && programs.contains(ColosseumProgram.word.rawValue))
        #expect(!programs.contains(ColosseumProgram.vista.rawValue) && !programs.contains(ColosseumProgram.face.rawValue))
        run.painter.budget = nil
        run.go(0.2, rate: 20, paints: true)
        #expect(!run.painter.frame.targets.contains { $0.texture == .fight })
    }

    @Test("what a GPU has been given is kept nowhere else, and is read again if the GPU loses it")
    func artIsLetGoOf() throws {
        RaidArtForTests.register()
        let held = HeldArt()
        var run = RaidRun(.leak) { RaidModel.read($0.rawValue).map(held.watching) }
        run.go(2, rate: 20, paints: true)
        #expect(held.read == 1 && held.living == 0)
        #expect(!run.painter.frame.draws.isEmpty)
        run.painter.lose()
        run.go(1, rate: 20, paints: true)
        #expect(held.read == 2 && held.living == 0)
        #expect(!run.painter.frame.draws.isEmpty)
    }

    @Test("the next boss is read once nothing is seen of the last, and is whole before it comes in")
    func bossesTakeTurns() {
        RaidArtForTests.register()
        let held = HeldArt()
        var run = RaidRun(.leak, life: 0.05) { RaidModel.read($0.rawValue).map(held.watching) }, seen = Set<RaidBoss>(), stages: [RaidBattle.Stage] = []
        run.go(60, rate: 20, paints: true) { now in
            let battle = now.battle, frame = now.painter.frame
            if stages.last != battle.stage { stages.append(battle.stage) }
            if battle.stage != .spoils { seen.insert(battle.boss) }
            #expect(held.read == seen.count + (battle.stage == .spoils ? 1 : 0), "\(battle.stage) of \(battle.boss)")
            if battle.stage == .spoils { #expect(frame.draws.isEmpty) }
            if battle.stage == .fighting { #expect(!frame.draws.isEmpty) }
        }
        #expect(seen.count == 2 && stages.contains(.spoils) && stages.last == .fighting)
    }

    @Test("nothing is drawn in a way that is not made ready beforehand", arguments: [RaidBoss.leak, .legacy, .null])
    func everythingIsWarmed(_ boss: RaidBoss) {
        var run = RaidRun(boss, life: 0.4), known = Set<String>()
        run.painter.budget = boss == .null ? 1_250_000 : nil
        for recipe in ColosseumFrame.recipes { known.insert("\(recipe.program.rawValue) \(recipe.blend.rawValue) \(recipe.isDeep)") }
        run.go(70, rate: 20, paints: true) { now in
            let frame = now.painter.frame, deep = Set(frame.targets.filter(\.isDeep).map(\.texture.rawValue))
            for pass in frame.passes where pass.kind == 0 {
                for batch in frame.batches[Int(pass.first)..<Int(pass.first + pass.count)] {
                    let key = "\(batch.program) \(batch.blend) \(deep.contains(pass.target))"
                    #expect(known.contains(key), "\(ColosseumProgram(rawValue: batch.program)?.name ?? "?") \(key)")
                }
            }
        }
    }
}

/// Counts the bosses whose pictures somebody still holds.
private final class HeldArt: @unchecked Sendable {
    private final class Watch {
        private weak var art: HeldArt?
        private let pixels: ColosseumBytes
        init(_ pixels: ColosseumBytes, for art: HeldArt) {
            self.art = art
            self.pixels = pixels
            art.count(1)
        }
        deinit { art?.count(-1) }
    }

    private let lock = NSLock()
    private var held = 0
    private var asked = 0
    var living: Int { lock.withLock { held } }
    var read: Int { lock.withLock { asked } }

    private func count(_ step: Int) { lock.withLock { held += step } }

    func watching(_ model: RaidModel) -> RaidModel {
        lock.withLock { asked += 1 }
        return RaidModel(name: model.name, figure: model.figure, coat: watch(model.coat), carving: watch(model.carving), stuff: watch(model.stuff))
    }

    private func watch(_ sheet: RaidPictures.Sheet) -> RaidPictures.Sheet {
        let kept = Watch(sheet.pixels, for: self)
        return RaidPictures.Sheet(
            width: sheet.width, height: sheet.height, pixels: ColosseumBytes(base: sheet.pixels.base, count: sheet.pixels.count, keeper: kept))
    }
}
