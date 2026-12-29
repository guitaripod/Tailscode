import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Colosseum war")
struct ColosseumWarTests {
    private static let screen = ColosseumScreen(width: 1280, height: 800)
    private static let palette = WallPalette.current(theme: .farReach)

    /// What can be told of a moment of the war.
    private struct Moment: Equatable {
        var fighters: [String]
        var moves: [ColosseumMove]
        var places: [ColosseumPoint]
        var tilts: [Double]
        var sparks: Int
        var callouts: [String]
    }

    /// Runs the demo's war, asked for `rate` times a second, and tells it at the moments asked for.
    private func fight(rate: Double, fight: ColosseumStyle.Fight = .lively, agents: Int = 6, to end: Double, at moments: [Double]) -> [Moment] {
        let composer = ColosseumComposer(scribe: CountingScribe())
        var war = ColosseumWar()
        var previous: AgentWall?
        var out: [Moment] = []
        var ticks = stride(from: 0.0, through: end, by: 1 / rate).map { ($0, false) } + moments.map { ($0, true) }
        ticks.sort { $0.0 < $1.0 || ($0.0 == $1.0 && !$0.1 && $1.1) }
        var beat = 0
        for (time, isAsked) in ticks {
            while Double(beat) * AgentDemo.colosseumBeat <= time {
                let at = Double(beat) * AgentDemo.colosseumBeat, now = ColosseumGlass.day.addingTimeInterval(at)
                let wall = AgentDemo.colosseumWall(now: now, beat: beat, agents: agents, previous: previous)
                previous = wall
                war.read(composer.compose(.of(wall, on: Self.screen, now: now), at: at), palette: Self.palette, fight: fight, at: at)
                beat += 1
            }
            war.advance(to: time)
            guard isAsked else { continue }
            out.append(
                Moment(
                    fighters: war.fighters.map(\.id), moves: war.fighters.map(\.act.move), places: war.fighters.map { $0.act.place(at: time).point },
                    tilts: war.fighters.map { $0.act.place(at: time).tilt }, sparks: war.sparks.count, callouts: war.callouts.map(\.saying.text)))
        }
        return out
    }

    @Test("the war is the same however often it is looked at")
    func isFreeOfTheFrameRate() {
        let moments = [4.21, 9.5, 17.33, 25.0, 38.77]
        let fast = fight(rate: 144, to: 40, at: moments), slow = fight(rate: 11, to: 40, at: moments)
        #expect(fast.count == moments.count)
        for (a, b) in zip(fast, slow) {
            #expect(a.fighters == b.fighters && a.moves == b.moves && a.callouts == b.callouts)
            for (p, q) in zip(a.places, b.places) { #expect(p.distance(to: q) < 0.001) }
        }
    }

    @Test("on glass of another size everybody stands on their island at once, and a call still out goes on")
    func isSeatedAtOnce() {
        let composer = ColosseumComposer(scribe: CountingScribe())
        var war = ColosseumWar()
        var previous: AgentWall?
        for beat in 0..<24 {
            let at = Double(beat) * AgentDemo.colosseumBeat, now = ColosseumGlass.day.addingTimeInterval(at)
            let wall = AgentDemo.colosseumWall(now: now, beat: beat, previous: previous)
            previous = wall
            war.read(composer.compose(.of(wall, on: Self.screen, now: now), at: at), palette: Self.palette, fight: .lively, at: at)
        }
        guard let wall = previous else { return }
        let at = 23.4, held = war.fighters.filter(\.act.isHeld).compactMap(\.act.step)
        #expect(!held.isEmpty)
        for glass in ColosseumGlass.all where glass.screen != Self.screen {
            war.read(composer.compose(.of(wall, on: glass.screen, now: ColosseumGlass.day.addingTimeInterval(at)), at: at), palette: Self.palette, fight: .lively, at: at)
            for fighter in war.fighters where fighter.leaving == nil {
                guard let isle = war.isle(fighter.slot) else { continue }
                #expect(fighter.act.place(at: at).point.distance(to: isle.home) < isle.size * 0.35, "\(glass.name): \(fighter.act.move)")
                #expect(fighter.act.home == isle.home, "\(glass.name)")
            }
            #expect(war.fighters.filter(\.act.isHeld).compactMap(\.act.step).count >= held.count, "\(glass.name)")
        }
    }

    @Test("every kind of call has its move, and a failed one goes off in the agent's own hands")
    func moves() {
        let kinds: [(ToolCallSummary.Kind?, Set<ColosseumMove>)] = [
            (.fileEdit, [.strike]), (.fileWrite, [.strike]), (.fileRead, [.scan]), (.fileSearch, [.scan]), (.webSearch, [.call]), (.webFetch, [.call]),
            (.subagent, [.summon]), (.workflow, [.summon]), (.taskTracking, [.build]), (.skill, [.study]), (.shell, [.cast]), (.other, [.jab]), (nil, [.jab]),
        ]
        for (kind, moves) in kinds {
            #expect(moves.contains(ColosseumMove(AgentStep(id: "s", words: "w", outcome: .running, kind: kind))), "\(String(describing: kind))")
        }
    }

    @Test("a fighter goes down only when its own turn fails and wins only when its own turn ends well")
    func standingIsTheAgentsOwn() {
        let composer = ColosseumComposer(scribe: CountingScribe())
        var war = ColosseumWar()
        var previous: AgentWall?
        for beat in 0..<140 {
            let now = ColosseumGlass.day.addingTimeInterval(Double(beat))
            let wall = AgentDemo.colosseumWall(now: now, beat: beat, previous: previous)
            previous = wall
            war.read(composer.compose(.of(wall, on: Self.screen, now: now), at: Double(beat)), palette: Self.palette, fight: .lively, at: Double(beat))
            for fighter in war.fighters where fighter.leaving == nil {
                let tile = wall.tiles.first { $0.id == fighter.id }!
                #expect(fighter.stance == ColosseumStance(tile.state))
                if let share = tile.contextShare { #expect(abs((fighter.health?.to ?? -1) - (1 - share)) < 1e-9) }
            }
            #expect(war.fighters.count <= 12 && war.sparks.count < 160 && war.callouts.count < 40, "beat \(beat): \(war.sparks.count) sparks")
        }
    }

    @Test("in the still Colosseum nobody moves and nothing flies")
    func stillIsStill() {
        let told = fight(rate: 30, fight: .still, to: 30, at: [5, 14, 29])
        for moment in told {
            #expect(moment.moves.allSatisfy { $0 == .rest })
            #expect(moment.sparks == 0 && moment.callouts.isEmpty)
        }
    }

    @Test("whatever the fight calls out was set beforehand")
    func calloutsAreReady() {
        let composer = ColosseumComposer(scribe: CountingScribe())
        var war = ColosseumWar()
        var previous: AgentWall?
        for beat in 0..<90 {
            let now = ColosseumGlass.day.addingTimeInterval(Double(beat))
            let wall = AgentDemo.colosseumWall(now: now, beat: beat, previous: previous)
            previous = wall
            let page = composer.compose(.of(wall, on: Self.screen, now: now), at: Double(beat))
            war.read(page, palette: Self.palette, fight: .lively, at: Double(beat))
            for callout in war.callouts where callout.start < Double(beat) + 1 {
                #expect(page.callouts[callout.saying.text] != nil || callout.start + callout.duration < Double(beat) + 1, "\(callout.saying.text) at \(beat)")
            }
        }
    }
}

@Suite("Colosseum way in and out")
struct ColosseumPassageTests {
    @Test("it opens over every corner of every glass and closes to nothing", arguments: ColosseumGlass.all.map(\.name))
    func coversTheGlass(name: String) {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen
        let orb = ColosseumRect(x: screen.width - 60, y: 62, width: 36, height: 36)
        var passage = ColosseumPassage()
        #expect(passage.isClosed(at: 0))
        passage.enter(from: orb, at: 10)
        let first = passage.iris(at: 10, on: screen)
        #expect(abs(first.center.x - orb.midX) < 0.5 && abs(first.radius - 18) < 0.5 && first.glass == 1)
        var before = first
        for n in 1...120 {
            let iris = passage.iris(at: 10 + Double(n) / 120, on: screen)
            #expect(iris.radius >= before.radius - 0.01, "it only grows")
            #expect(iris.glass <= before.glass + 0.001)
            before = iris
        }
        #expect(passage.isOpen(at: 12))
        let last = passage.iris(at: 12, on: screen)
        for corner in [(0.0, 0.0), (screen.width, 0), (0, screen.height), (screen.width, screen.height)] {
            #expect(hypot(corner.0 - last.center.x, corner.1 - last.center.y) <= last.radius)
        }
        #expect(last.glass < 0.001 && last.alpha == 1)
        passage.leave(to: nil, at: 12)
        #expect(!passage.isClosed(at: 12.1) && passage.isClosed(at: 13.5))
        #expect(abs(passage.iris(at: 13.5, on: screen).radius - 18) < 1.5, "back into what it came out of")
    }

    @Test("turned round, held or let go at any moment, it never jumps")
    func neverJumps() {
        let screen = ColosseumScreen(width: 390, height: 844, scale: 3)
        var passage = ColosseumPassage()
        passage.enter(from: ColosseumRect(x: 330, y: 60, width: 36, height: 36), at: 0)
        func step(at time: Double, _ change: (inout ColosseumPassage) -> Void) {
            let before = passage.iris(at: time, on: screen)
            change(&passage)
            let after = passage.iris(at: time, on: screen)
            #expect(abs(before.radius - after.radius) < 0.01 && before.center.distance(to: after.center) < 0.01 && abs(before.alpha - after.alpha) < 0.01)
        }
        step(at: 0.11) { $0.leave(to: nil, at: 0.11) }
        step(at: 0.16) { $0.enter(from: nil, at: 0.16) }
        step(at: 0.31) { $0.hold($0.openness(at: 0.31), at: 0.31) }
        passage.hold(0.42, at: 0.4)
        #expect(passage.moves(at: 50), "a finger holds it for as long as it likes")
        step(at: 50) { $0.release(opening: false, speed: -3, at: 50) }
        #expect(passage.openness(at: 50.05) < 0.42)
        #expect(passage.isClosed(at: 52))
        for n in 0...200 { #expect(passage.openness(at: 50 + Double(n) / 100) > -0.08, "it does not turn inside out") }
    }

    @Test("for whoever asked for less motion it only fades")
    func fades() {
        let screen = ColosseumScreen(width: 390, height: 844, scale: 3)
        var passage = ColosseumPassage()
        passage.fades = true
        passage.enter(from: ColosseumRect(x: 330, y: 60, width: 36, height: 36), at: 0)
        for n in 0...20 {
            let iris = passage.iris(at: Double(n) / 20, on: screen)
            #expect(iris.glass == 0 && iris.radius > 460 && iris.center == ColosseumPoint(x: 195, y: 422))
        }
    }
}

@Suite("Colosseum frames")
struct ColosseumWorldTests {
    private static let screen = ColosseumScreen(width: 390, height: 844, scale: 2, insets: .init(top: 59, bottom: 34), touch: true)

    private static func style(_ room: ColosseumRoom) -> ColosseumStyle {
        var style = ColosseumStyle.standard
        style.room = room
        return style
    }

    private func reading(_ beat: Int, agents: Int = 6, style: ColosseumStyle = Self.style(.board), screen: ColosseumScreen = Self.screen) -> ColosseumReading {
        let now = ColosseumGlass.day.addingTimeInterval(Double(beat))
        return ColosseumReading(
            wall: AgentDemo.colosseumWall(now: now, beat: beat, agents: agents), hour: AgentDemo.hour(now: now), theme: .farReach, screen: screen, style: style, now: now)
    }

    @Test("a frame is whole: every batch has its quads, its buffer and its textures", arguments: [ColosseumRoom.board, .hunt])
    func framesAreWhole(_ room: ColosseumRoom) {
        let world = ColosseumWorld(scribe: CountingScribe())
        #expect(world.draw(at: 0) { _ in Issue.record("nothing to draw yet") } == nil)
        var targets: Set<ColosseumTexture> = []
        var kept: [Int32: Int] = [:]
        for n in 0..<240 {
            let time = Double(n) / 20
            if n % 20 == 0 { world.read(reading(n / 20, style: Self.style(room)), at: time) }
            world.draw(at: time) { frame in
                #expect(frame.width == 780 && frame.height == 1688)
                for target in frame.targets { targets.insert(target.texture) }
                for picture in frame.pictures { targets.insert(picture.texture) }
                for upload in frame.uploads { kept[upload.buffer.rawValue] = upload.quads.count }
                for pass in frame.passes {
                    #expect(pass.target == 0 || targets.contains(ColosseumTexture(rawValue: pass.target)!), "pass into \(pass.target)")
                    let end = Int(pass.first + pass.count)
                    guard pass.kind == 0 else {
                        #expect(end <= frame.fills.count)
                        for fill in frame.fills[Int(pass.first)..<end] { #expect(Int(fill.start + fill.count) <= frame.points.count) }
                        continue
                    }
                    #expect(end <= frame.batches.count)
                    for batch in frame.batches[Int(pass.first)..<end] {
                        #expect(ColosseumProgram(rawValue: batch.program) != nil && batch.count > 0)
                        #expect(Int(batch.first + batch.count) <= (batch.buffer == 0 ? frame.quads.count : kept[batch.buffer] ?? 0))
                        for texture in [batch.texture0, batch.texture1, batch.texture2] where texture != 0 {
                            #expect(targets.contains(ColosseumTexture(rawValue: texture)!) || [ColosseumTexture.dawn, .casting].contains { $0.rawValue == texture }, "\(texture)")
                            #expect(texture != pass.target, "a pass reads what it draws into")
                        }
                    }
                }
                for quad in frame.quads {
                    let numbers = [quad.rect, quad.m, quad.color, quad.a, quad.b]
                    #expect(numbers.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite })
                }
                #expect(frame.quads.count < 4000, "\(frame.quads.count) quads")
            }
        }
        #expect(targets.isSuperset(of: room == .board ? [.sky, .ground, .relief, .light, .faces, .marks, .words] : [.light, .faces, .words]))
    }

    @Test("for whoever asked for less motion nothing shows until it is painted, and then it fades in")
    func fadesInWhole() {
        let world = ColosseumWorld(scribe: CountingScribe())
        world.passage { $0 = ColosseumPassage(); $0.fades = true; $0.enter(from: nil, at: 0) }
        world.read(reading(0), at: 0)
        var shown: [Float] = [], painted = 0
        for n in 0..<90 {
            _ = world.draw(at: Double(n) / 60) { frame in
                let isPainting = frame.passes.contains { [ColosseumTexture.sky.rawValue, ColosseumTexture.ground.rawValue].contains($0.target) }
                if isPainting { painted = n }
                let globe = frame.batches.first { $0.program == ColosseumProgram.globe.rawValue }
                shown.append(frame.isWhole ? 1 : globe.map { frame.quads[Int($0.first)].color.w } ?? 0)
            }
        }
        #expect(painted > 0 && shown.last == 1 && shown.prefix(painted).allSatisfy { $0 == 0 }, "\(painted): \(shown)")
        for (a, b) in zip(shown, shown.dropFirst()) { #expect(b >= a && b - a < 0.2) }
    }

    @Test("an island whose plate changes height stays in sight and glides, with its agent and its words on it")
    func heaves() throws {
        let screen = try #require(ColosseumGlass.all.first { $0.name == "iPhone" }).screen
        let composer = ColosseumComposer(scribe: CountingScribe())
        var painter = ColosseumPainter(), previous: AgentWall?, beat = 0, heaves = 0
        var grounds: [Int: Double] = [:], feet: [String: Double] = [:], words: [String: Double] = [:], sizes: [Int: Double] = [:]
        for frame in 0..<(60 * 60) {
            let time = Double(frame) / 60
            if Double(beat) * AgentDemo.colosseumBeat <= time {
                let now = ColosseumGlass.day.addingTimeInterval(time)
                let wall = AgentDemo.colosseumWall(now: now, beat: beat, previous: previous)
                previous = wall
                painter.take(
                    composer.compose(.of(wall, on: screen, now: now), at: time), palette: WallPalette.current(theme: .farReach), source: AppTheme.farReach.dark, style: .standard, at: time)
                beat += 1
            }
            let isPainted = painter.paint(at: time)
            #expect(isPainted)
            let scene = painter.scene
            guard time > 3 else { continue }
            for (slot, stand) in scene.stands {
                let (alive, drop) = stand.presence(at: time), live = stand.live(at: time)
                #expect(alive == 1 && drop == 0, "island \(slot) is gone at \(time)")
                #expect(live.plate.maxY == stand.isle.plate.maxY && live.plate.height > 20)
                if let was = grounds[slot] { #expect(abs(live.ground - was) < 6, "the ground of \(slot) jumps at \(time)") }
                if let was = sizes[slot] { #expect(abs(live.size - was) < 6, "the agent on \(slot) is another size at once at \(time)") }
                if stand.shift(at: time) != 0 { heaves += 1 }
                (grounds[slot], sizes[slot]) = (live.ground, live.size)
            }
            var stood: [String: Double] = [:]
            for fighter in scene.war.fighters where fighter.act.move == .rest && fighter.stance == .frozen {
                guard let stand = scene.stands[fighter.slot] else { continue }
                let at = fighter.act.place(at: time).point.y + stand.shift(at: time) * fighter.act.carried(at: time)
                #expect(abs(at - stand.live(at: time).home.y) < 0.001, "\(fighter.id) is not on its ground at \(time)")
                if let was = feet[fighter.id] { #expect(abs(at - was) < 6, "\(fighter.id) jumps at \(time)") }
                stood[fighter.id] = at
            }
            feet = stood
            var read: [String: Double] = [:]
            for word in scene.print.words {
                guard let slot = word.said.slot, let stand = scene.stands[slot] else { continue }
                let y = ColosseumPrint.place(word, at: time).y + stand.lift(at: time).drop
                if word.since < time - 0.02, let was = words[word.said.key] { #expect(abs(y - was) < 9, "\(word.said.key) jumps at \(time)") }
                read[word.said.key] = y
            }
            words = read
        }
        #expect(heaves > 20, "nothing the demo does asks for a taller plate")
    }

    /// The sheet the islands are painted on, kept as a GPU would keep it: what was painted where, and
    /// what of it has been wiped since.
    private struct Sheet {
        var whole: [SIMD4<Float>] = []
        private var size = (0, 0)

        mutating func take(_ frame: ColosseumFrame) {
            if let target = frame.targets.first(where: { $0.texture == .ground }), size != (target.width, target.height) {
                size = (target.width, target.height)
                whole = []
            }
            for pass in frame.passes where pass.target == ColosseumTexture.ground.rawValue {
                if pass.clears == 1 { whole = [] }
                for batch in frame.batches[Int(pass.first)..<Int(pass.first + pass.count)] {
                    for quad in frame.quads[Int(batch.first)..<Int(batch.first + batch.count)] {
                        if batch.program == ColosseumProgram.isle.rawValue { whole.append(quad.color) } else { whole.removeAll { Self.crosses($0, quad.rect) } }
                    }
                }
            }
        }

        /// Whether the rock painted at `rock` lies under any of the box round a middle.
        private static func crosses(_ rock: SIMD4<Float>, _ box: SIMD4<Float>) -> Bool {
            rock.x < box.x + box.z / 2 && rock.x + rock.z > box.x - box.z / 2 && rock.y < box.y + box.w / 2 && rock.y + rock.w > box.y - box.w / 2
        }
    }

    @Test("an island in sight is whole, however the glass is bent and whoever comes and goes", arguments: [0.05, 0.4, 3.0])
    func islandsStayWhole(every gap: Double) throws {
        let glasses = try ["Duo", "Duo as a book", "Duo", "Duo as a book"].map { name in try #require(ColosseumGlass.all.first { $0.name == name }).screen }
        let turns: [(screen: Int, agents: Int)] = [(0, 6), (1, 6), (1, 5), (2, 5), (2, 6), (3, 3), (0, 3), (0, 1), (0, 4), (1, 6), (2, 2), (3, 6)]
        let composer = ColosseumComposer(scribe: CountingScribe())
        var painter = ColosseumPainter(), sheet = Sheet(), taken = -1
        for frame in 0..<Int((Double(turns.count) * gap + 3) * 60) {
            let time = Double(frame) / 60, turn = min(turns.count - 1, Int(time / gap))
            if turn != taken {
                taken = turn
                let wall = AgentDemo.colosseumWall(now: ColosseumGlass.day, beat: 4, agents: turns[turn].agents)
                painter.take(
                    composer.compose(.of(wall, on: glasses[turns[turn].screen]), at: time), palette: WallPalette.current(theme: .farReach),
                    source: AppTheme.farReach.dark, style: .standard, at: time)
            }
            let isPainted = painter.paint(at: time)
            #expect(isPainted)
            sheet.take(painter.frame)
            for (slot, stand) in painter.scene.stands where stand.presence(at: time).alive > 0 {
                let isle = stand.isle, scale = Float(painter.scene.screen.scale)
                let rock = SIMD4(Float(isle.cell.x), Float(isle.ground), Float(isle.cell.width), Float(isle.depth)) * scale
                #expect(sheet.whole.contains(rock), "island \(slot) is seen with a piece missing at \(time)")
            }
        }
        #expect(sheet.whole.count == painter.scene.stands.count, "what is gone is wiped")
    }

    @Test("what was painted once is not painted again, until the GPU loses it")
    func keepsWhatItPainted() {
        let world = ColosseumWorld(scribe: CountingScribe())
        world.read(reading(0), at: 0)
        var baked = 0
        for n in 0..<120 { world.draw(at: Double(n) / 60) { baked += $0.passes.filter { $0.target == ColosseumTexture.sky.rawValue || $0.target == ColosseumTexture.ground.rawValue }.count } }
        #expect(baked > 0)
        baked = 0
        for n in 120..<180 { world.draw(at: Double(n) / 60) { baked += $0.passes.filter { $0.target == ColosseumTexture.sky.rawValue || $0.target == ColosseumTexture.ground.rawValue }.count } }
        #expect(baked == 0, "nothing is painted twice")
        world.lose()
        world.read(reading(1), at: 3.1)
        var words = 0
        for n in 0..<120 {
            world.draw(at: 3.1 + Double(n) / 60) {
                baked += $0.passes.filter { $0.target == ColosseumTexture.sky.rawValue || $0.target == ColosseumTexture.ground.rawValue }.count
                words += $0.patches.count
            }
        }
        #expect(baked > 0 && words > 10, "everything lost is painted again")
    }

    @Test("it is drawn as often as something moves and no oftener")
    func paces() {
        var still = Self.style(.board)
        still.fight = .still
        for (agents, style, wanted) in [(3, Self.style(.board), [ColosseumPace.full, .steady]), (3, still, [.still]), (0, Self.style(.board), [.calm])] {
            let world = ColosseumWorld(scribe: CountingScribe())
            var pace: ColosseumPace?
            for n in 0..<360 {
                let time = Double(n) / 30
                if n == 0 { world.read(reading(0, agents: agents, style: style), at: time) }
                pace = world.draw(at: time) { _ in }
            }
            #expect(pace.map(wanted.contains) == true, "\(agents) agents: \(String(describing: pace))")
            world.press("approve", held: 12)
            #expect(world.draw(at: 12) { _ in } == .full, "a hold fills up in front of whoever holds it")
            world.press(nil)
            #expect(world.draw(at: 12.5) { _ in }.map(wanted.contains) == true)
        }
    }

    /// How dark the last frame is: the strength of the shade drawn over all of it.
    private func shade(_ world: ColosseumWorld, from: Double, to: Double) -> (depth: Float, pace: ColosseumPace?) {
        var depth: Float = 0, pace: ColosseumPace?
        for time in stride(from: from, through: to, by: 1.0 / 20) {
            pace = world.draw(at: time) { frame in
                let shades = frame.batches.filter { $0.program == ColosseumProgram.veil.rawValue && $0.buffer == 0 }
                depth = shades.compactMap { batch in frame.quads[Int(batch.first)].color.w }.max() ?? 0
            }
        }
        return (depth, pace)
    }

    @Test("it goes dark only when all is quiet and nobody stirs, and is light again at once")
    func dims() {
        var style = Self.style(.board)
        style.dimAfter = 20
        let world = ColosseumWorld(scribe: CountingScribe())
        world.read(reading(0, agents: 0, style: style), at: 0)
        #expect(shade(world, from: 0, to: 19).depth == 0)
        let dark = shade(world, from: 19, to: 34)
        #expect(dark.depth > 0.6 && dark.pace == .drowsy, "\(dark)")
        world.stir(at: 34)
        let light = shade(world, from: 34, to: 36)
        #expect(light.depth == 0 && light.pace == .calm, "\(light)")
        world.rest(at: 36)
        #expect(world.isResting && shade(world, from: 36, to: 40).depth > 0.6, "dark when asked")
        world.stir(at: 40)
        #expect(!world.isResting && shade(world, from: 40, to: 42).depth == 0)
        world.read(reading(1, agents: 3, style: style), at: 42)
        #expect(shade(world, from: 42, to: 90).depth == 0, "never while anybody works")
    }

    @Test("every program is written for both kinds of GPU")
    func programsAreWritten() {
        let library = ColosseumShaders.metal()
        for part in ColosseumShaders.parts { #expect(part.text.filter { $0 == "{" }.count == part.text.filter { $0 == "}" }.count, "\(part.name)") }
        for program in ColosseumProgram.allCases {
            let source = ColosseumShaders.glsl(program)
            #expect(source.vertex.contains("gl_Position") && source.fragment.contains("void main"), "\(program.name)")
            #expect(["VERT", "BODY"].contains { library.contains("\($0)(\(program.vertex))") }, "\(program.name)")
            #expect(["FRAG", "SKIN"].contains { library.contains("\($0)(\(program.fragment))") }, "\(program.name)")
        }
    }

    @Test("a function that reads the frame's own settings is handed them, without which no Apple GPU has a program at all")
    func settingsAreHandedOver() {
        for part in ColosseumShaders.parts {
            var header = "", readers = 0
            for line in part.text.split(separator: "\n") {
                if line.hasPrefix("float") || line.hasPrefix("void") || line.hasPrefix("FRAG") || line.hasPrefix("VERT") || line.hasPrefix("BODY") || line.hasPrefix("SKIN") { header = String(line) }
                guard line.hasPrefix(" "), line.contains(/\bu\.[a-z]/) else { continue }
                readers += 1
                #expect(!header.hasPrefix("float") && !header.hasPrefix("void") || header.contains("(WITH"), "\(part.name): \(header)")
            }
            #expect(readers > 0 || part.name != "hunt")
        }
    }

    @Test func aFightRunsAtTheDisplaysOwnPaceUpTo165() {
        for hz in [60.0, 75, 120, 144, 165] { #expect(ColosseumPace.fullRate(refreshHz: hz) == Int(hz)) }
        #expect(ColosseumPace.fullRate(refreshHz: 240) == 120)
        #expect(ColosseumPace.fullRate(refreshHz: 360) == 120)
        #expect(ColosseumPace.fullRate(refreshHz: .nan) == 60)
        #expect(ColosseumPace.fullRate(refreshHz: 0) == 60)
    }

    @Test func aWarmPhoneIsDrawnSlowerBeforeItIsHot() {
        let phone = ThermalState.allCases.map { ColosseumPace.cap(120, heat: $0, savesPower: false, isHandheld: true) }
        #expect(phone == [120, 60, 30, 30])
        let mac = ThermalState.allCases.map { ColosseumPace.cap(120, heat: $0, savesPower: false, isHandheld: false) }
        #expect(mac == [120, 120, 60, 30])
        #expect(ColosseumPace.cap(120, heat: .nominal, savesPower: true, isHandheld: true) == 60)
        #expect(ColosseumPace.cap(24, heat: .fair, savesPower: true, isHandheld: true) == 24)
    }

    @Test func aHotPhoneSlowsItsFacesAndOnlyOneAtItsLimitStopsThem() {
        for pose in [FacePose.idle, .asleep] {
            #expect(FaceMotion.frameRate(pose, heat: .fair, savesPower: false) == FaceMotion.frameRate(pose))
            #expect(FaceMotion.frameRate(pose, heat: .serious, savesPower: false) == ActivityTuning.frameRate / 3)
            #expect(FaceMotion.frameRate(pose, heat: .critical, savesPower: false) == nil)
            #expect(FaceMotion.frameRate(pose, heat: .nominal, savesPower: true) == nil)
        }
    }
}
