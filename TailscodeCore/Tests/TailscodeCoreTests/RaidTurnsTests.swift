import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// What becomes of a fight when the sessions, the movement or the room change under it.
@Suite("Raid turns")
struct RaidTurnsTests {
    init() { RaidArtForTests.register() }

    /// A battle fed by hand.
    private struct Bout {
        var battle = RaidBattle()
        let tempo = RaidMetronome()
        var time = 1.0
        var heard: [RaidSoundCall] = []

        init(_ boss: RaidBoss, life: Double = 1) { battle.resume(boss, life: life, round: 0, kills: 4) }

        mutating func go(_ seconds: Double, _ tiles: [WallTile], until done: (RaidBattle) -> Bool = { _ in false }) {
            let ends = time + seconds
            while time < ends, !done(battle) {
                battle.read(
                    tiles.enumerated().map { RaidMuster(slot: $0.offset, tile: $0.element) }, palette: WallPalette.current(theme: .outerRim), field: RaidField(), at: time,
                    tempo: tempo)
                battle.advance(to: time, tempo: tempo)
                heard += battle.sounds
                battle.sounds.removeAll()
                time += 1.0 / 30
            }
        }

        var scores: [RaidTrack?] { heard.compactMap { if case .score(let track, _, _, _, _) = $0 { .some(track) } else { nil } } }
    }

    private static func tile(_ id: String = "one", _ state: WallState = .working, steps: [AgentStep] = []) -> WallTile {
        WallTile(
            id: id, profileID: "p", sessionID: id, title: id, machine: "m", chip: nil, state: state, words: "", detail: nil, startedAt: nil, stateSince: nil, ask: nil,
            contextShare: nil, steps: steps, fade: 0, unread: false)
    }

    private static let running = AgentStep(id: "call", words: "swift test", outcome: .running, kind: .shell)

    @Test("a call that was out before anybody looked is taken up, and one that was back is not told again")
    func whatRanBefore() {
        var bout = Bout(.daemon)
        let done = AgentStep(id: "before", words: "ls", outcome: .done, kind: .shell)
        bout.go(1, [Self.tile(steps: [Self.running, done])])
        #expect(bout.battle.heroes.first?.queue.map(\.step?.id) == ["call"])
        #expect(bout.battle.spoils.calls == 0)
    }

    @Test("a call that falls off the list without an end lets its hero go")
    func chantsEnd() {
        var bout = Bout(.daemon)
        bout.go(20, [Self.tile(steps: [Self.running])])
        #expect(bout.battle.stage == .fighting && bout.battle.heroes.first?.act.move == .chant)
        bout.go(3, [Self.tile()])
        #expect(bout.battle.heroes.first?.act.move != .chant)
        #expect(bout.battle.strikes.contains { $0.took != nil } || bout.battle.life < 1)
    }

    @Test("a turn that ends with a call still out lets its hero go as well")
    func turnsEndChants() {
        var bout = Bout(.daemon)
        bout.go(20, [Self.tile(steps: [Self.running]), Self.tile("two")])
        #expect(bout.battle.heroes.first { $0.id == "one" }?.act.move == .chant)
        bout.go(2, [Self.tile("one", .finished(.done), steps: [Self.running]), Self.tile("two")])
        #expect(bout.battle.heroes.first { $0.id == "one" }?.act.move != .chant)
    }

    @Test("one that is down stays down when the army leaves, and is counted once", arguments: [RaidBattle.Stage.spoils, .falling, .finishing])
    func theDeadStayDown(_ when: RaidBattle.Stage) {
        var bout = Bout(.daemon, life: 0.03)
        bout.go(60, [Self.tile()]) { $0.stage == when }
        #expect(bout.battle.stage == when)
        let next = bout.battle.next
        bout.go(3, [])
        #expect(bout.battle.stage == .camp && bout.battle.life == 1 && bout.battle.kills == 5)
        if when == .spoils { #expect(bout.battle.boss == next) }
        #expect(bout.battle.boss != .daemon)
        let met = bout.battle.boss
        bout.go(12, [Self.tile()])
        #expect(bout.battle.boss == met && bout.battle.kills == 5 && bout.battle.life > 0.5)
        #expect(bout.scores.contains(.camp))
    }

    @Test("one that was not dead yet has its second life when the army comes back")
    func theFirstOneRisesLater() {
        var bout = Bout(.regression, life: 0.03)
        bout.go(60, [Self.tile()]) { $0.stage == .falling }
        bout.go(3, [])
        #expect(bout.battle.boss == .regression && bout.battle.hasRisen && bout.battle.kills == 4)
        #expect(abs(bout.battle.life - 0.36) < 0.001)
    }

    @Test("movement turned off in the middle takes away what was in the air, and the score; turned on, both come back")
    func stillnessTakesHold() {
        var run = RaidRun(.daemon)
        run.go(30)
        #expect(run.battle.stage == .fighting && !run.battle.strikes.isEmpty)
        run.style.fight = .still
        run.go(2)
        let before = run.heard.count
        run.go(20) {
            #expect($0.battle.strikes.isEmpty && $0.battle.casts.isEmpty && $0.battle.lashes.isEmpty && $0.battle.knocks.isEmpty && $0.battle.volleys.isEmpty)
            #expect($0.battle.heroes.allSatisfy { $0.act.move == .ready && $0.queue.isEmpty })
        }
        #expect(run.heard.count == before)
        run.style.fight = ColosseumStyle.standard.fight
        run.go(12)
        let since = run.heard.dropFirst(before)
        #expect(since.contains { if case .score(let track, _, _, _, _) = $0 { track != nil } else { false } })
        #expect(since.contains { if case .play = $0 { true } else { false } })
        #expect(!run.battle.strikes.isEmpty)
    }

    @Test("a fight that never moved is never heard")
    func stillnessIsSilent() {
        var run = RaidRun(.daemon, life: 0.2)
        run.style.fight = .still
        run.go(120, rate: 10)
        #expect(run.battle.kills > 0)
        #expect(!run.heard.contains { if case .score(let track, _, _, _, _) = $0 { track != nil } else { false } })
    }

    @Test("the score goes only where it was last told to go")
    func scoreHasOneMind() {
        var later: [RaidSoundCall] = []
        later.plan(.duck(6, at: 1, attack: 0, hold: 0, release: 0))
        later.plan(.score(.victory, at: 2, entry: .nextBeat, fade: 0.5, skipIntro: false))
        later.plan(.score(.camp, at: 1, entry: .nextBar, fade: 1.6, skipIntro: false))
        #expect(later.count == 2 && later.last == .score(.camp, at: 1, entry: .nextBar, fade: 1.6, skipIntro: false))
    }

    @Test("on the way from one room to the other nothing of either can be pressed but the corner")
    func roomsChangeUnderNoFinger() {
        let world = ColosseumWorld(scribe: CountingScribe(), ledger: RaidLedger(), isPatient: true)
        func reading(_ room: ColosseumRoom) -> ColosseumReading {
            var style = ColosseumStyle.standard
            style.room = room
            return ColosseumReading(
                wall: AgentDemo.colosseumWall(now: ColosseumGlass.day, beat: 3), hour: nil, theme: .outerRim,
                screen: ColosseumScreen(width: 1200, height: 800, tools: [.more, .close]), style: style, now: ColosseumGlass.day)
        }
        func isWhole(_ controls: [ColosseumControl]) -> Bool { controls.contains { !$0.kind.isTool } }
        #expect(isWhole(world.read(reading(.board), at: 0)))
        for frame in 0..<10 { world.draw(at: Double(frame) / 60) { _ in } }
        let turning = world.read(reading(.raid), at: 0.2)
        #expect(!isWhole(turning) && turning.contains { $0.kind == .close })
        var turned: Double?
        for frame in 12..<90 where turned == nil {
            world.draw(at: Double(frame) / 60) { _ in }
            if world.hasTurned { turned = Double(frame) / 60 } else { #expect(!isWhole(world.controls)) }
        }
        #expect(turned != nil && isWhole(world.controls))
        #expect(isWhole(world.read(reading(.raid), at: 1.6)))
        #expect(isWhole(world.read(reading(.raid), at: 1.7)))
    }

    @Test("a figure whose skin hangs on a bone it does not have is turned away")
    func bonesAreThere() throws {
        let names = RaidArtForTests.names.filter { $0.hasSuffix(".rbm") }
        #expect(names.count == RaidBoss.allCases.count || names.count >= RaidBoss.round.count)
        for name in names {
            let bytes = try #require(RaidArt.bytes(name))
            var data = Data(bytes.raw)
            let figure = try #require(RaidFigure(ColosseumBytes(data)), "\(name)")
            let skin = 32 + figure.joints.count * 32
            data[skin + 5 * ColosseumMold.stride + ColosseumMold.bones + 2] = UInt8(figure.joints.count)
            #expect(RaidFigure(ColosseumBytes(data)) == nil, "\(name)")
        }
    }

    @Test("a stick walks round the fight and stays there, and the view goes back when it is told to")
    func walking() {
        var run = RaidRun(.daemon)
        run.go(16, paints: true)
        let before = run.painter.scene.camera.yaw
        var time = run.time
        func frame(_ push: ColosseumPoint, resets: Bool = false) {
            time += 1.0 / 60
            run.painter.walks(push, resets: resets, at: time)
            _ = run.painter.paint(at: time, tempo: run.tempo)
        }
        for _ in 0..<90 { frame(ColosseumPoint(x: 1, y: 0.5)) }
        #expect(run.painter.scene.walk.x == 1 && run.painter.scene.walk.y > 0.5)
        #expect(run.painter.scene.camera.yaw > before + 0.05 && run.painter.scene.camera.yaw <= RaidSight.swings + abs(run.painter.scene.sight.camera.yaw))
        for _ in 0..<30 { frame(ColosseumPoint(x: 0, y: 0)) }
        #expect(run.painter.scene.walk.x == 1)
        frame(ColosseumPoint(x: 0, y: 0), resets: true)
        #expect(run.painter.scene.walk == ColosseumPoint(x: 0, y: 0))
    }

    @Test("what is heavy is felt when it lands, the strongest of it, and the army's every blow is not")
    func feeling() {
        var hands = RaidHands(PadHub())
        func blow(_ cue: RaidCue, _ at: Double) -> RaidSoundCall { .play(cue, at: at, gain: 1, pan: 0, pitch: 1) }
        #expect(hands.feel([blow(.hitLight, 1), blow(.hitHeavy, 1), .duck(6, at: 1, attack: 0, hold: 0, release: 0)], at: 1) == nil)
        #expect(hands.feel([blow(.hitCritical, 2), blow(.staggerBreak, 2)], at: 1.9) == nil)
        #expect(hands.feel([], at: 2)?.pattern == .break)
        #expect(hands.feel([blow(.hitCritical, 2.1)], at: 2.1) == nil)
        #expect(hands.feel([blow(.hitCritical, 3)], at: 3)?.pattern == .blow)
        #expect(hands.feel([blow(.bombBlast, 4)], at: 9) == nil)
    }

    @Test("the raid has the right stick for as long as it is looked into, and leaves every button to the app")
    func claiming() {
        let hub = PadHub(), desk = ColosseumDesk(scribe: CountingScribe(), clock: { 1 })
        desk.take(hub)
        #expect(hub.taken.sticks == [.right] && hub.taken.buttons.isEmpty)
        desk.take(nil)
        #expect(hub.taken == PadHub.Taken())
    }
}
