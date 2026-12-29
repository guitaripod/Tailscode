import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// The clockwork every client shares, on a clock a test turns by hand.
@Suite struct ColosseumDeskTests {
    private final class Kept: @unchecked Sendable {
        private let lock = NSLock()
        private var _time = 100.0
        private var _standings: [ColosseumStanding] = []
        private var _controls: [[ColosseumControl]] = []

        private func locked<Value>(_ body: () -> Value) -> Value {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }

        var time: Double {
            get { locked { _time } }
            set { locked { _time = newValue } }
        }
        var standings: [ColosseumStanding] { locked { _standings } }
        var pages: [[ColosseumControl]] { locked { _controls } }
        func tell(_ standing: ColosseumStanding) { locked { _standings.append(standing) } }
        func tell(_ controls: [ColosseumControl]) { locked { _controls.append(controls) } }
    }

    private let kept = Kept()
    private let desk: ColosseumDesk
    private let orb = ColosseumRect(x: 20, y: 40, width: 36, height: 36)

    init() {
        let kept = kept
        desk = ColosseumDesk(scribe: CountingScribe(), clock: { kept.time })
        desk.reports.standing = { kept.tell($0) }
        desk.reports.controls = { kept.tell($0) }
    }

    private func reading(_ beat: Int = 0, width: Double = 1200) -> ColosseumReading {
        var style = ColosseumStyle.standard
        style.room = .board
        return ColosseumReading(
            wall: AgentDemo.colosseumWall(now: ColosseumGlass.day, beat: beat), hour: nil, theme: .farReach,
            screen: ColosseumScreen(width: width, height: 800, tools: [.more, .close]), style: style, now: ColosseumGlass.day)
    }

    /// Draws the frame that is shown `step` seconds after the last.
    @discardableResult
    private func draw(after step: Double) -> (pace: ColosseumPace, painted: Set<ColosseumTexture>) {
        kept.time += step
        var painted: Set<ColosseumTexture> = []
        let pace = desk.draw(at: kept.time) { painted = Set($0.passes.compactMap { ColosseumTexture(rawValue: .init($0.target)) }) }
        return (pace, painted)
    }

    private func settle(until done: () -> Bool) async {
        for _ in 0..<3000 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func theWayInWaitsForSomethingToShowAndEachStandingIsToldOnce() async {
        desk.enter(from: orb, fades: false)
        #expect(draw(after: 1).pace == .still)
        #expect(kept.standings.isEmpty && desk.openness == 0)
        desk.read(reading())
        await settle { !kept.pages.isEmpty }
        await settle {
            draw(after: 1.0 / 60)
            return kept.standings.count >= 2
        }
        #expect(kept.standings == [.underWay, .open] && desk.openness > 0.99)
        desk.leave(to: orb, fades: false)
        for _ in 0..<90 { draw(after: 1.0 / 60) }
        #expect(kept.standings == [.underWay, .open, .underWay, .gone])
    }

    @Test(arguments: ColosseumRoom.allCases) func aSmallWindowHasComeInOnceItIsClear(room: ColosseumRoom) async {
        var reading = reading()
        reading.screen = ColosseumScreen(width: 338, height: 44, isGlimpse: true)
        reading.style.room = room
        desk.read(reading)
        await settle { !kept.pages.isEmpty }
        for _ in 0..<12 { draw(after: 1.0 / 60) }
        #expect(kept.standings.isEmpty, "it is shown while the mist is still in it")
        await settle {
            draw(after: 1.0 / 60)
            return !kept.standings.isEmpty
        }
        #expect(kept.standings == [.open])
        reading.style.room = room.next
        desk.read(reading)
        await settle {
            draw(after: 1.0 / 60)
            return kept.standings.count >= 3
        }
        #expect(kept.standings == [.open, .underWay, .open], "its next room is not shown before it is painted either")
    }

    @Test func theGlobesPictureIsLetGoOfOnceTheWorldIsAllThereIs() async {
        desk.read(reading())
        await settle { !kept.pages.isEmpty }
        desk.enter(from: orb, fades: false)
        var globes: [Bool] = [], drops: [Bool] = []
        func look(_ frames: Int) {
            for _ in 0..<frames {
                kept.time += 1.0 / 60
                _ = desk.draw(at: kept.time) {
                    globes.append($0.targets.contains { $0.texture == .world })
                    drops.append($0.drops.contains(.world))
                }
            }
        }
        look(120)
        desk.leave(to: orb, fades: false)
        look(20)
        #expect(globes.first == true && globes.last == true && globes.contains(false))
        #expect(drops.count { $0 } == 1)
        #expect(drops.firstIndex(of: true) == globes.firstIndex(of: false))
    }

    @Test func aFrameThatTookLongHoldsTheGlobeWhereItWas() async {
        desk.read(reading())
        await settle { !kept.pages.isEmpty }
        desk.enter(from: orb, fades: false)
        draw(after: 0)
        draw(after: 2)
        #expect(desk.openness < 0.1)
        for _ in 0..<4 { draw(after: 0.4) }
        #expect(desk.openness < 0.75)
        for _ in 0..<120 { draw(after: 1.0 / 60) }
        #expect(kept.standings.last == .open)
    }

    @Test func aWorldThatStoodForLongLeavesAtOnce() async {
        desk.read(reading())
        await settle { !kept.pages.isEmpty }
        desk.enter(from: orb, fades: false)
        for _ in 0..<120 { draw(after: 1.0 / 60) }
        kept.time += 3600
        desk.leave(to: orb, fades: false)
        for _ in 0..<12 { draw(after: 1.0 / 60) }
        #expect(desk.openness < 0.4)
        for _ in 0..<60 { draw(after: 1.0 / 60) }
        #expect(kept.standings.last == .gone)
    }

    @Test func onlyTheLatestOfManyReadingsHasToBeSet() async {
        for width in stride(from: 900.0, through: 1300, by: 4) { desk.read(reading(width: width)) }
        await settle { kept.pages.last?.first { $0.kind == .close }.map { $0.rect.maxX > 1200 } ?? false }
        #expect(kept.pages.last?.first { $0.kind == .close }.map { $0.rect.maxX > 1200 } ?? false)
        #expect(kept.pages.count < 100)
    }

    @Test func whatWasLostIsPaintedAgain() async {
        #expect(!desk.recovers())
        desk.read(reading())
        await settle { !kept.pages.isEmpty }
        #expect(draw(after: 0).painted.contains(.ground))
        for _ in 0..<240 { draw(after: 1.0 / 60) }
        #expect(!draw(after: 1.0 / 60).painted.contains(.ground))
        let pages = kept.pages.count
        desk.lose()
        #expect(desk.recovers() && !desk.recovers())
        await settle { kept.pages.count > pages }
        #expect(draw(after: 1.0 / 60).painted.contains(.ground))
    }
}
