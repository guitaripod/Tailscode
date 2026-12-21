import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let epoch = Date(timeIntervalSince1970: 1_800_000_000)
private let stage = ArenaStage(width: 1280, height: 640)
private let theme = AppTheme.rosePine
private let wall = WallPalette.current(theme: theme)

/// Runs the demo fight for `seconds`, asking for a frame `rate` times a second, and returns the
/// rumble and every frame asked for at a whole second.
private func fight(seconds: Double, rate: Double, still: Bool = false) -> (ArenaRumble, [Int: ArenaFrame]) {
    var rumble = ArenaRumble()
    rumble.still = still
    var beat = 0
    var nextRead = 0.0
    var seconds_: [Int: ArenaFrame] = [:]
    var t = 0.0
    let tick = 1 / rate
    while t <= seconds + 1e-9 {
        while nextRead <= t + 1e-9 {
            rumble.read(AgentDemo.arenaWall(now: epoch.addingTimeInterval(nextRead), beat: beat), at: nextRead, stage: stage)
            beat += 1
            nextRead = Double(beat) * AgentDemo.arenaBeat
        }
        let whole = (t * 1000).rounded() / 1000
        let frame = rumble.frame(at: t, stage: stage, palette: wall, now: epoch.addingTimeInterval(t))
        if abs(whole - whole.rounded()) < 1e-9 { seconds_[Int(whole.rounded())] = frame }
        t += tick
    }
    return (rumble, seconds_)
}

@Suite("Arena")
struct ArenaRumbleTests {
    @Test("every kind of call maps to its move, and a failed call always backfires")
    func moves() {
        let cases: [(ToolCallSummary.Kind?, ArenaMove)] = [
            (.fileEdit, .strike), (.fileWrite, .strike), (.shell, .cast), (.fileRead, .scout),
            (.fileSearch, .scout), (.webSearch, .volley), (.webFetch, .volley), (.subagent, .summon),
            (.workflow, .summon), (.taskTracking, .rally), (.skill, .flare), (.other, .jab), (nil, .jab),
        ]
        for (kind, move) in cases {
            #expect(ArenaAct.move(for: AgentStep(id: "s", words: "w", outcome: .running, kind: kind)) == move)
            #expect(ArenaAct.move(for: AgentStep(id: "s", words: "w", outcome: .failed, kind: kind)) == .backfire)
        }
        let edit = AgentStep(id: "s", words: "w", outcome: .done, kind: .fileEdit, object: "a.swift", added: 12, removed: 3)
        #expect(ArenaAct.label(for: edit) == "+12 \u{2212}3")
    }

    @Test("the fight is the same whether it is drawn at 120 frames a second or 37")
    func frameRateFree() {
        let (_, fast) = fight(seconds: 30, rate: 120)
        let (_, slow) = fight(seconds: 30, rate: 37)
        for second in [5, 12, 20, 29] {
            guard let a = fast[second], let b = slow[second] else { continue }
            #expect(a.fighters.map(\.id) == b.fighters.map(\.id))
            for (x, y) in zip(a.fighters, b.fighters) {
                #expect(abs(x.x - y.x) < 0.01 && abs(x.y - y.y) < 0.01, "fighter \(x.id) at \(second) s")
                #expect(x.move == y.move)
            }
        }
    }

    @Test("a slot is a fighter's for as long as it is in the arena, and nobody shares one")
    func slotsHold() {
        let (_, frames) = fight(seconds: 60, rate: 30)
        var owner: [String: Int] = [:]
        for second in frames.keys.sorted() {
            let frame = frames[second]!
            let slots = frame.fighters.map(\.slot)
            #expect(Set(slots).count == slots.count)
            for fighter in frame.fighters {
                if let was = owner[fighter.id] { #expect(was == fighter.slot) }
                owner[fighter.id] = fighter.slot
            }
        }
    }

    @Test("health is only the window a fighter has left, whatever hits it blocks")
    func healthIsTheWindow() {
        var rumble = ArenaRumble()
        let read = AgentDemo.arenaWall(now: epoch, beat: 9)
        rumble.read(read, at: 0)
        let frame = rumble.frame(at: 20, stage: stage, palette: wall, now: epoch)
        for card in frame.roster {
            let tile = read.tiles.first { $0.id == card.id }!
            switch (card.health, tile.contextShare) {
            case (let health?, let share?): #expect(abs(health - (1 - share)) < 1e-9)
            case (nil, nil): break
            default: Issue.record("card \(card.id) health \(String(describing: card.health))")
            }
        }
    }

    @Test("a fighter waiting on the person is frozen in place and calls for them")
    func frozenWaits() {
        var rumble = ArenaRumble()
        rumble.read(AgentDemo.arenaWall(now: epoch, beat: 0), at: 0)
        var asked = AgentDemo.arenaWall(now: epoch, beat: 0)
        for beat in 1...40 {
            asked = AgentDemo.arenaWall(now: epoch, beat: beat)
            if asked.tiles.contains(where: { $0.state.isNeedsYou }) { break }
        }
        let id = asked.tiles.first { $0.state.isNeedsYou }!.id
        rumble.read(asked, at: 3)
        let one = rumble.frame(at: 5, stage: stage, palette: wall, now: epoch)
        let two = rumble.frame(at: 9, stage: stage, palette: wall, now: epoch)
        let a = one.fighters.first { $0.id == id }!, b = two.fighters.first { $0.id == id }!
        #expect(a.move == .frozen && b.move == .frozen)
        #expect(a.x == b.x && a.y == b.y)
        #expect(two.callouts.contains { $0.text == "!" })
        #expect(two.roster.first { $0.id == id }!.needsYou)
    }

    @Test("a turn that fails is knocked out and the arena says so")
    func knockout() {
        var rumble = ArenaRumble()
        var saw = false
        for beat in 0..<80 {
            let t = Double(beat) * AgentDemo.arenaBeat
            rumble.read(AgentDemo.arenaWall(now: epoch.addingTimeInterval(t), beat: beat), at: t, stage: stage)
            let frame = rumble.frame(at: t + 0.3, stage: stage, palette: wall, now: epoch.addingTimeInterval(t))
            if frame.fighters.contains(where: { $0.move == .knockout }),
                frame.callouts.contains(where: { $0.text == ArenaMove.knockout.title })
            {
                saw = true
                break
            }
        }
        #expect(saw)
    }

    @Test("held still, nothing moves and nothing flies between reads")
    func still() {
        var rumble = ArenaRumble()
        rumble.still = true
        for beat in 0..<12 {
            let t = Double(beat) * AgentDemo.arenaBeat
            rumble.read(AgentDemo.arenaWall(now: epoch.addingTimeInterval(t), beat: beat), at: t, stage: stage)
            _ = rumble.frame(at: t, stage: stage, palette: wall, now: epoch)
        }
        let a = rumble.frame(at: 13, stage: stage, palette: wall, now: epoch)
        let b = rumble.frame(at: 13.9, stage: stage, palette: wall, now: epoch)
        #expect(!a.fighters.isEmpty)
        for (x, y) in zip(a.fighters, b.fighters) {
            #expect(x.id == y.id && x.x == y.x && x.y == y.y && x.tilt == y.tilt)
        }
        #expect(!b.callouts.contains { $0.weight == .hit })
        #expect(b.shakeX == 0 && b.shakeY == 0)
    }

    @Test(
        "two lines of words never cover each other while both are showing",
        arguments: [stage, ArenaStage(width: 420, height: 912, top: 280)])
    func wordsKeepApart(stage: ArenaStage) {
        var rumble = ArenaRumble()
        var beat = 0
        var t = 0.0
        var checked = 0
        while t < 60 {
            if Double(beat) * AgentDemo.arenaBeat <= t {
                rumble.read(AgentDemo.arenaWall(now: epoch.addingTimeInterval(t), beat: beat), at: t, stage: stage)
                beat += 1
            }
            let frame = rumble.frame(at: t, stage: stage, palette: wall, now: epoch.addingTimeInterval(t))
            let hits = frame.callouts.filter { $0.weight == .hit && $0.alpha > 0.35 }
            for (i, a) in hits.enumerated() {
                for b in hits.dropFirst(i + 1) {
                    let reach = (ArenaWords.width(of: a.text, size: a.size / 0.2) + ArenaWords.width(of: b.text, size: b.size / 0.2)) / 2
                    let apart = abs(a.x - b.x) >= reach * 0.98 || abs(a.y - b.y) >= a.size * 1.2
                    #expect(apart, "\(a.text) and \(b.text) overlap at \(t)")
                    checked += 1
                }
            }
            t += 1.0 / 30
        }
        #expect(checked > 20)
    }

    @Test("the ground keeps clear of the chrome a client lays over the top")
    func groundClearsChrome() {
        let covered = ArenaStage(width: 420, height: 912, top: 300)
        let ground = ArenaGround(stage: covered)
        for slot in 0..<ArenaGround.slots {
            #expect(ground.home(slot).y - ground.size >= covered.top)
        }
        #expect(ArenaStage(width: 400, height: 400, top: 900).top == 200)
    }

    @Test("a scene's outlines, layers and fills all point inside it")
    func sceneIsWhole() {
        let (_, frames) = fight(seconds: 12, rate: 30)
        var scene = ArenaScene()
        scene.build(frames[12]!, palette: theme.dark, wall: wall, scale: 2)
        #expect(!scene.items.isEmpty)
        #expect(scene.points.allSatisfy { $0.isFinite })
        let pairs = Int32(scene.points.count / 2)
        for contour in scene.contours { #expect(contour.count >= 3 && contour.start + contour.count <= pairs) }
        var fills = 0
        for item in scene.items {
            switch item {
            case .fill(let fill):
                fills += 1
                #expect(fill.layerStart + fill.layerCount <= Int32(scene.layers.count))
                #expect(scene.layers[Int(fill.layerStart)].operation == .add)
                #expect(fill.maxX > fill.minX && fill.maxY > fill.minY)
            case .sprites(let start, let count):
                #expect(start + count <= Int32(scene.sprites.count))
            }
        }
        #expect(fills > 12)
        for layer in scene.layers { #expect(layer.contourStart + layer.contourCount <= Int32(scene.contours.count)) }
    }

    @Test("a frame of six fighters is cheap enough for 120 a second")
    func cost() {
        var rumble = ArenaRumble()
        var scene = ArenaScene()
        var beat = 0
        let frames = 1200
        let clock = ContinuousClock()
        var simulate = Duration.zero, build = Duration.zero
        var points = 0
        for n in 0..<frames {
            let t = Double(n) / 120
            if t >= Double(beat) * AgentDemo.arenaBeat {
                rumble.read(AgentDemo.arenaWall(now: epoch.addingTimeInterval(t), beat: beat), at: t, stage: stage)
                beat += 1
            }
            var frame = ArenaFrame.empty
            simulate += clock.measure { frame = rumble.frame(at: t, stage: stage, palette: wall, now: epoch) }
            build += clock.measure { scene.build(frame, palette: theme.dark, wall: wall, scale: 2) }
            points = max(points, scene.points.count / 2)
        }
        let simUS = Double(simulate.components.attoseconds / 1_000_000_000_000 + simulate.components.seconds * 1_000_000) / Double(frames)
        let buildUS = Double(build.components.attoseconds / 1_000_000_000_000 + build.components.seconds * 1_000_000) / Double(frames)
        print("ARENA_BENCH frames=\(frames) simulate=\(Int(simUS))us build=\(Int(buildUS))us points=\(points)")
        #expect(simUS + buildUS < 8333)
    }
}
