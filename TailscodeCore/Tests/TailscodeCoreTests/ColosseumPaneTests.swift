import Foundation
import Testing

@testable import TailscodeCore

@Suite("Colosseum out of a small window")
struct ColosseumPaneTests {
    private static let screen = ColosseumScreen(width: 402, height: 874, scale: 3, insets: .init(top: 62, bottom: 34), touch: true)
    private static let button = ColosseumRect(x: 116, y: 66, width: 268, height: 44)
    private static let window = ColosseumPort(corner: 22, line: 1 / 3, tint: SIMD4(1, 1, 1, 0.28))

    private func opened(at time: Double = 0) -> ColosseumPassage {
        var passage = ColosseumPassage()
        passage.enter(from: Self.button, of: Self.window, at: time)
        return passage
    }

    private func edges(_ pane: ColosseumPane) -> [Double] {
        [pane.center.x - pane.width / 2, pane.center.y - pane.height / 2, pane.center.x + pane.width / 2, pane.center.y + pane.height / 2]
    }

    @Test("it sets out as the very button and only grows until it is the whole screen", arguments: ColosseumGlass.all.map(\.name))
    func growsOutOfTheButton(name: String) throws {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen
        let button = ColosseumRect(x: screen.width * 0.3, y: 20, width: screen.width * 0.6, height: 44)
        var passage = ColosseumPassage()
        passage.enter(from: button, of: Self.window, at: 5)
        let first = try #require(passage.pane(at: 5, on: screen))
        #expect(zip(edges(first), [button.x, button.y, button.maxX, button.maxY]).allSatisfy { abs($0 - $1) < 0.01 })
        #expect(first.corner == 22 && first.still == 1 && first.line == 1 && first.bevel == 0 && first.dusk == 0 && first.alpha == 1)
        var before = edges(first)
        for n in 1...180 {
            let now = edges(try #require(passage.pane(at: 5 + Double(n) / 120, on: screen)))
            #expect(now[0] <= before[0] + 0.001 && now[1] <= before[1] + 0.001 && now[2] >= before[2] - 0.001 && now[3] >= before[3] - 0.001)
            before = now
        }
        #expect(passage.isOpen(at: 6.5))
        let last = try #require(passage.pane(at: 6.5, on: screen))
        #expect(abs(last.width - screen.width) < 1.5 && abs(last.height - screen.height) < 2 && last.corner < 1 && last.still == 0 && last.bevel == 0 && last.line == 0)
    }

    @Test("it comes home onto the button, says so, lies on it for a moment and is gone")
    func landsOnTheButton() throws {
        var passage = opened()
        passage.leave(to: Self.button, of: Self.window, at: 2)
        var landed: Double?, closed: Double?
        for n in 0..<240 {
            let time = 2 + Double(n) / 240
            let pane = try #require(passage.pane(at: time, on: Self.screen))
            if landed == nil, passage.hasLanded(at: time) {
                landed = time
                #expect(zip(edges(pane), [116.0, 66, 384, 110]).allSatisfy { abs($0 - $1) < 1.5 }, "\(edges(pane))")
                #expect(pane.alpha == 1 && pane.still == 1 && abs(pane.corner - 22) < 1)
            }
            if closed == nil, passage.isClosed(at: time) { closed = time } else if closed == nil { #expect(passage.moves(at: time)) }
            #expect(pane.width > 268 * 0.95 && pane.height > 44 * 0.9, "it is only pressed a little")
        }
        let home = try #require(landed), gone = try #require(closed)
        #expect(home - 2 > 0.25 && home - 2 < 0.5, "home after \(home - 2)")
        #expect(abs(gone - home - ColosseumPassage.rests) < 0.01)
        #expect(try #require(passage.pane(at: gone, on: Self.screen)).alpha < 0.001)
    }

    @Test("turned round, held or let go at any moment, it never jumps")
    func neverJumps() throws {
        var passage = opened()
        func step(at time: Double, _ change: (inout ColosseumPassage) -> Void) throws {
            let before = try #require(passage.pane(at: time, on: Self.screen))
            change(&passage)
            let after = try #require(passage.pane(at: time, on: Self.screen))
            #expect(zip(edges(before), edges(after)).allSatisfy { abs($0 - $1) < 0.01 } && before.alpha == after.alpha)
        }
        try step(at: 0.12) { $0.leave(to: Self.button, of: Self.window, at: 0.12) }
        try step(at: 0.17) { $0.enter(from: Self.button, of: Self.window, at: 0.17) }
        try step(at: 0.3) { $0.hold($0.openness(at: 0.3), from: Self.button, of: Self.window, at: 0.3) }
        #expect(!passage.hasLanded(at: 9) && !passage.isClosed(at: 9))
        passage.hold(0.5, aside: ColosseumPoint(x: 40, y: 160), at: 10)
        try step(at: 10) { $0.release(opening: false, speed: -2, flung: ColosseumPoint(x: 100, y: 500), at: 10) }
        #expect(passage.hasLanded(at: 10.6))
        passage.hold(0, at: 11)
        passage.release(opening: false, speed: 0, at: 11)
        #expect(passage.hasLanded(at: 11.0) && passage.isClosed(at: 11.2), "let go of at home it is home")
    }

    @Test("what is seen in it is never pulled out of shape and never reaches past the world")
    func showsTheWorldAsItIs() throws {
        let passage = opened()
        for n in 0...60 {
            let pane = try #require(passage.pane(at: Double(n) / 60, on: Self.screen)), view = pane.view(of: Self.screen)
            let across = pane.width / view.scale / 2, down = pane.height / view.scale / 2
            #expect(view.scale > 0.6 && view.scale < 1.001)
            #expect(view.middle.x - across > -0.01 && view.middle.x + across < 402.01 && view.middle.y + down < 874.01)
            #expect(abs(view.middle.y - down) < 0.01, "the world hangs from its upper edge, so nothing slides in it")
        }
    }

    @Test("it lies unseen on its window for as long as it waits, and then sets out at once from there")
    func waitsUnseen() throws {
        var passage = ColosseumPassage()
        passage.wait(on: Self.button, of: Self.window)
        for time in [0.0, 1, 60] {
            #expect(passage.moves(at: time) && !passage.isClosed(at: time) && !passage.isOpen(at: time) && passage.openness(at: time) == 0)
            #expect(try #require(passage.pane(at: time, on: Self.screen)).alpha == 0)
            #expect(passage.overdue(at: time + 1, after: time, step: 0.05) == 0)
        }
        passage.enter(from: Self.button, of: Self.window, at: 61)
        let first = try #require(passage.pane(at: 61, on: Self.screen)), next = try #require(passage.pane(at: 61 + 1 / 120, on: Self.screen))
        #expect(!passage.isWaiting && first.alpha == 1 && abs(first.height - 44) < 0.01)
        #expect(next.height - first.height > 5 && next.height - first.height < 20, "\(next.height)")
    }

    @Test("it waits for the world to be painted, sets out clear of any mist and drops no frame on the way", arguments: ColosseumRoom.allCases)
    func setsOutPainted(room: ColosseumRoom) {
        let desk = ColosseumDesk(scribe: CountingScribe(), clock: { 0 }), now = ColosseumGlass.day
        let told = ColosseumTold()
        desk.reports.standing = { told.note($0) }
        var style = ColosseumStyle.standard
        style.room = room
        #expect(desk.draw(at: 0) { _ in } == .still)
        desk.ready(on: Self.button, of: Self.window)
        #expect(desk.draw(at: 0) { _ in } == .full, "it goes on asking for frames until there is a page")
        desk.read(
            ColosseumReading(wall: AgentDemo.colosseumWall(now: now, beat: 0, agents: 5), hour: nil, theme: .farReach, screen: Self.screen, style: style, now: now))
        var time = 0.0
        while !(desk.world.isPainted && desk.world.isStaffed), time < 40 {
            _ = desk.draw(at: time) { frame in
                #expect(!frame.passes.contains { $0.target == ColosseumTexture.world.rawValue }, "nobody sees the world yet")
            }
            time += 1 / 120.0
            usleep(1000)
        }
        #expect(desk.world.isPainted && desk.world.isStaffed && told.all.isEmpty, "nobody hears of it while it waits")
        desk.enter(from: Self.button, of: Self.window, fades: false)
        var mists: [Float] = []
        for n in 0..<40 {
            _ = desk.draw(at: time + Double(n) / 120) { frame in
                #expect(frame.batches.contains { $0.program == ColosseumProgram.pane.rawValue })
                mists.append(contentsOf: frame.quads.suffix(1).map(\.m.w))
            }
        }
        #expect(mists.count == 40 && mists.allSatisfy { $0 == 0 }, "\(mists)")
        #expect(told.all == [.underWay])
    }

    @Test("whatever is read while it waits stands painted in the next frame, wherever it moved to")
    func paintsWhatChangedAtOnce() {
        let world = ColosseumWorld(scribe: CountingScribe()), now = ColosseumGlass.day
        var style = ColosseumStyle.standard
        style.room = .board
        world.passage {
            $0 = ColosseumPassage()
            $0.wait(on: Self.button, of: Self.window)
        }
        for (n, agents) in [5, 6, 3].enumerated() {
            world.read(
                ColosseumReading(
                    wall: AgentDemo.colosseumWall(now: now, beat: n, agents: agents), hour: n == 0 ? nil : AgentDemo.hour(now: now), theme: .farReach, screen: Self.screen,
                    style: style, now: now), at: Double(n))
            var grounds: [Int] = []
            for frame in 0..<4 {
                _ = world.draw(at: Double(n) + Double(frame) / 120) { grounds.append($0.passes.count { $0.target == ColosseumTexture.ground.rawValue }) }
            }
            #expect(world.isPainted && (n > 0 || grounds[0] >= agents) && grounds.dropFirst().allSatisfy { $0 == 0 }, "\(agents): \(grounds)")
        }
    }

    @Test("a small window's corners are cut out of what is drawn, and out of no picture of it", arguments: ColosseumRoom.allCases)
    func cutsItsCorners(room: ColosseumRoom) {
        let world = ColosseumWorld(scribe: CountingScribe()), now = ColosseumGlass.day
        let strip = ColosseumScreen(width: 268, height: 44, scale: 3, insets: .init(left: 10, right: 10), touch: true, isGlimpse: true)
        var style = ColosseumStyle.standard
        style.room = room
        world.trim(to: 22)
        world.read(
            ColosseumReading(wall: AgentDemo.colosseumWall(now: now, beat: 0, agents: 5), hour: nil, theme: .farReach, screen: strip, style: style, now: now), at: 0)
        func cuts(_ frame: ColosseumFrame) -> [ColosseumBatch] { frame.batches.filter { $0.blend == ColosseumBatch.Blend.cut.rawValue && $0.program == ColosseumProgram.veil.rawValue } }
        for n in 0..<30 {
            _ = world.draw(at: Double(n) / 30) { frame in
                #expect(cuts(frame).map(\.count) == [4] && cuts(frame).last == frame.batches.last, "the last thing drawn")
                #expect(frame.quads.suffix(4).allSatisfy { $0.rect.z == 66 && $0.rect.w == 66 })
            }
        }
        _ = world.draw(at: 2, trims: false) { #expect(cuts($0).isEmpty) }
        world.trim(to: 0)
        _ = world.draw(at: 2.1) { #expect(cuts($0).isEmpty) }
    }

    @Test("a side bar's portal has its foot melt in what is drawn, and in no picture of it", arguments: ColosseumRoom.allCases)
    func meltsItsFoot(room: ColosseumRoom) {
        let world = ColosseumWorld(scribe: CountingScribe()), now = ColosseumGlass.day
        let portal = ColosseumScreen(width: 338, height: 272, scale: 3, insets: .init(top: 130, bottom: 40), touch: true, isGlimpse: true)
        var style = ColosseumStyle.standard
        style.room = room
        world.melt(40)
        world.read(
            ColosseumReading(wall: AgentDemo.colosseumWall(now: now, beat: 0, agents: 5), hour: nil, theme: .farReach, screen: portal, style: style, now: now), at: 0)
        func cuts(_ frame: ColosseumFrame) -> [ColosseumBatch] { frame.batches.filter { $0.blend == ColosseumBatch.Blend.cut.rawValue && $0.program == ColosseumProgram.veil.rawValue } }
        for n in 0..<30 {
            _ = world.draw(at: Double(n) / 30) { frame in
                #expect(cuts(frame).map(\.count) == [1] && cuts(frame).last == frame.batches.last, "the last thing drawn")
                #expect(frame.quads.last.map { $0.rect == SIMD4(507, 756, 1014, 120) } == true)
            }
        }
        _ = world.draw(at: 2, trims: false) { #expect(cuts($0).isEmpty) }
    }

    @Test("without a window it is a globe, and with less motion neither")
    func onlyOutOfAWindow() {
        var passage = opened()
        passage.fades = true
        #expect(passage.pane(at: 0.2, on: Self.screen) == nil)
        passage.fades = false
        passage.leave(to: ColosseumRect(x: 10, y: 10, width: 36, height: 36), at: 2)
        #expect(passage.pane(at: 2.1, on: Self.screen) == nil && !passage.hasLanded(at: 4) && passage.isClosed(at: 4))
        passage.enter(from: Self.button, of: Self.window, at: 5)
        passage.leave(to: nil, at: 6)
        #expect(passage.pane(at: 6.1, on: Self.screen) != nil, "it goes back into what it came out of")
        passage.forgetOrigin()
        #expect(passage.pane(at: 6.1, on: Self.screen) == nil)
    }

    @Test("the picture the window left behind is laid once and let go of with the world's own", arguments: ColosseumRoom.allCases)
    func laysThePictureOnce(room: ColosseumRoom) throws {
        let world = ColosseumWorld(scribe: CountingScribe()), now = ColosseumGlass.day
        var style = ColosseumStyle.standard
        style.room = room
        world.passage { $0 = opened() }
        world.glance(ColosseumStill(width: 804, height: 132, pixels: ColosseumBytes(Data(count: 804 * 132 * 4))))
        #expect(world.draw(at: 0) { _ in } == nil, "the picture comes before there is a page, and has to wait for one")
        world.read(
            ColosseumReading(wall: AgentDemo.colosseumWall(now: now, beat: 0, agents: 5), hour: nil, theme: .farReach, screen: Self.screen, style: style, now: now),
            at: 0)
        var laid = 0, panes = 0, dropped = 0, globes = 0
        for n in 0..<150 {
            _ = world.draw(at: Double(n) / 60) { frame in
                laid += frame.pictures.count { $0.texture == .glance && $0.ends }
                dropped += frame.drops.count { $0 == .glance }
                panes += frame.batches.count { $0.program == ColosseumProgram.pane.rawValue }
                globes += frame.batches.count { $0.program == ColosseumProgram.globe.rawValue }
                #expect(frame.quads.allSatisfy { [$0.rect, $0.m, $0.color, $0.a, $0.b].allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite } })
            }
        }
        #expect(laid == 1 && dropped == 1 && panes > 20 && globes == 0, "\(laid) \(dropped) \(panes) \(globes)")
        #expect(ColosseumStill(width: 4, height: 4, pixels: ColosseumBytes(Data(count: 60))) == nil)
    }
}

@Suite("What a small window costs")
struct ColosseumGlanceCostTests {
    private static let strip = ColosseumScreen(width: 268, height: 44, scale: 3, insets: .init(left: 10, right: 10), touch: true, isGlimpse: true)

    @Test("it is drawn no more often than what moves in it can be seen to")
    func isDrawnSeldom() {
        #expect([ColosseumPace.calm, .steady, .full].map { $0.rate(glimpsedAt: 30) } == [10, 15, 30])
        #expect([ColosseumPace.calm, .steady, .full].map { $0.rate(glimpsedAt: 15) } == [10, 15, 15])
    }

    @Test("with one agent at work it is drawn less than thirty times a second, taken over a minute", arguments: ColosseumRoom.allCases)
    func restsBetweenBlows(room: ColosseumRoom) {
        let world = ColosseumWorld(scribe: CountingScribe()), now = ColosseumGlass.day
        var style = ColosseumStyle.standard
        style.room = room
        var time = 0.0, next = 0.0, beat = 0, frames = 0
        while time < 70 {
            if time >= next {
                world.read(
                    ColosseumReading(
                        wall: AgentDemo.colosseumWall(now: now.addingTimeInterval(time), beat: beat, agents: 1), hour: nil, theme: .farReach, screen: Self.strip,
                        style: style, now: now.addingTimeInterval(time)), at: time)
                (beat, next) = (beat + 1, next + AgentDemo.colosseumBeat)
            }
            let pace = world.draw(at: time) { _ in } ?? .still
            if time >= 10 { frames += 1 }
            time += 1 / Double(pace.rate(glimpsedAt: 30))
        }
        #expect(frames <= 60 * (room == .board ? 20 : room == .raid ? 26 : 28), "\(frames / 60) a second")
    }

    @Test("a strip keeps next to nothing for words, and draws its faces every other frame", arguments: ColosseumRoom.allCases)
    func keepsLittle(room: ColosseumRoom) {
        let world = ColosseumWorld(scribe: CountingScribe()), now = ColosseumGlass.day
        var style = ColosseumStyle.standard
        style.room = room
        world.budget = 1_250_000
        var faces = 0, frames = 0, sheet = 0, glows = 0, shadows = 0
        for n in 0..<360 {
            let time = Double(n) / 30
            if n % 30 == 0 {
                world.read(
                    ColosseumReading(
                        wall: AgentDemo.colosseumWall(now: now.addingTimeInterval(time), beat: n / 30, agents: 5), hour: nil, theme: .farReach, screen: Self.strip,
                        style: style, now: now.addingTimeInterval(time)), at: time)
            }
            _ = world.draw(at: time) { frame in
                guard n >= 180 else { return }
                frames += 1
                faces += frame.passes.contains { [ColosseumTexture.faces, .casting].map(\.rawValue).contains($0.target) } ? 1 : 0
                glows += frame.passes.count { $0.target == ColosseumTexture.haze.rawValue }
                shadows += frame.passes.count { $0.target == ColosseumTexture.dusk.rawValue }
                sheet = frame.targets.first { $0.texture == .words }.map { $0.width * $0.height } ?? 0
            }
        }
        #expect(frames == 180 && sheet <= 32 * 32)
        #expect(faces >= 80 && faces <= 100, "\(faces) of \(frames)")
        #expect(glows <= 46 && shadows <= 46, "\(glows) and \(shadows)")
    }
}

@Suite struct ColosseumStillTests {
    @Test func theLightOfAPictureHasItsColoursAndNoneOfItsShapes() throws {
        let wide = 804, tall = 132
        var data = Data(count: wide * tall * 4)
        for row in 0..<tall { for x in 0..<wide where (x / 3) % 2 == 0 { data[(row * wide + x) * 4 + (x < wide / 2 ? 0 : 2)] = 240 } }
        let still = try #require(ColosseumStill(width: wide, height: tall, pixels: ColosseumBytes(data)))
        let glow = still.glow(), rows = ColosseumStill.glowRows
        #expect(glow.count == wide * rows * 4)
        let pixels = UnsafeRawBufferPointer(start: glow.base, count: glow.count)
        func at(_ x: Int, _ row: Int, _ part: Int) -> Int { Int(pixels[(row * wide + x) * 4 + part]) }
        #expect(at(20, 5, 0) > 90 && at(20, 5, 2) < 20 && at(780, 5, 2) > 90 && at(780, 5, 0) < 20)
        var steepest = 0
        for row in 0..<rows { for x in 1..<wide { for part in 0..<3 { steepest = max(steepest, abs(at(x, row, part) - at(x - 1, row, part))) } } }
        #expect(steepest <= 3)
    }
}

/// What a desk told, in order.
private final class ColosseumTold: @unchecked Sendable {
    private let lock = NSLock()
    private var said: [ColosseumStanding] = []
    var all: [ColosseumStanding] { lock.withLock { said } }
    func note(_ standing: ColosseumStanding) { lock.withLock { said.append(standing) } }
}
