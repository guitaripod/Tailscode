import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// The tiger cub after the agents: that each of them can be told apart, that nothing it does to them is made up, and that
/// it is fair game itself.
@Suite("Hunt")
struct HuntTests {
    init() { CastArtForTests.register() }

    /// A hunt fed by hand on one screen, sixty times a second.
    private struct Chase {
        var war = HuntWar()
        let sight: HuntSight
        var time = 1.0

        init(_ screen: ColosseumScreen, agents: Int) throws {
            let wall = AgentDemo.colosseumWall(now: ColosseumGlass.day, beat: 3, agents: agents, helpers: 0, previous: nil)
            let page = ColosseumComposer(scribe: CountingScribe()).hunt(.of(wall, on: screen, style: .standard, now: ColosseumGlass.day), at: 0)
            sight = HuntSight.make(page.layout, agents: agents)
            war.reels = try #require(TigerReels.shared)
        }

        mutating func go(_ seconds: Double, _ tiles: [WallTile], each: (HuntWar) -> Void = { _ in }) {
            let ends = time + seconds
            while time < ends {
                war.read(tiles.enumerated().map { RaidMuster(slot: $0.offset, tile: $0.element) }, palette: WallPalette.current(theme: .farReach), field: sight.field, still: false, at: time)
                war.advance(to: time)
                each(war)
                time += 1.0 / 60
            }
        }
    }

    private static let strip = ColosseumScreen(width: 338, height: 44, scale: 3, insets: .init(left: 8, right: 8), isGlimpse: true)
    private static let shortStrip = ColosseumScreen(width: 268, height: 44, scale: 3, insets: .init(left: 8, right: 8), isGlimpse: true)
    private static let phone = ColosseumScreen(width: 402, height: 874, scale: 3, insets: .init(top: 62, bottom: 34))

    private static let desk = ColosseumScreen(width: 1200, height: 800, scale: 1)

    private static func tile(_ id: Int, _ state: WallState = .working, steps: [AgentStep] = []) -> WallTile {
        WallTile(
            id: "\(id)", profileID: "p", sessionID: "\(id)", title: "\(id)", machine: "m", chip: nil, state: state, words: "", detail: nil, startedAt: nil, stateSince: nil,
            ask: nil, contextShare: nil, steps: steps, fade: 0, unread: false)
    }

    private static func call(_ n: Int, _ outcome: AgentOutcome) -> AgentStep { AgentStep(id: "call \(n)", words: "swift test", outcome: outcome, kind: .shell) }

    @Test("every film of the tiger is there, goes one way through time and stays within what is shipped")
    func films() throws {
        let reels = try #require(TigerReels.shared)
        for clip in TigerClip.allCases {
            let reel = reels[clip]
            #expect(reel.frames.count > 4 && reel.length > 0.3)
            #expect(zip(reel.frames, reel.frames.dropFirst()).allSatisfy { $0.time < $1.time }, "\(clip)")
            #expect(reel.pixels(of: 0) != nil && reel.pixels(of: reel.frames.count - 1) != nil, "\(clip)")
        }
        #expect(reels[.leap].flight != nil && reels[.gallop].pace > 1)
    }

    @Test("through the small window everybody stands clear of everybody nearly all of the time", arguments: [1, 2, 3, 5, 8])
    func apart(agents: Int) throws {
        var chase = try Chase(Self.strip, agents: agents), frames = 0, covered = 0
        let tiles = (0..<agents).map { Self.tile($0) }
        chase.go(2, tiles)
        chase.go(40, tiles) { war in
            frames += 1
            let places = war.agents.filter { $0.slip == nil && $0.hero.act.move != .dash }.map(\.x).sorted()
            if zip(places, places.dropFirst()).contains(where: { $1 - $0 < 0.62 }) { covered += 1 }
        }
        #expect(Double(covered) / Double(frames) < 0.06, "\(covered) of \(frames)")
    }

    @Test("the tiger never holds anybody at an end of the ground", arguments: [1, 2, 3, 5], ["strip", "short strip", "phone", "desk"])
    func nobodyIsPinned(agents: Int, name: String) throws {
        let screens = ["strip": Self.strip, "short strip": Self.shortStrip, "phone": Self.phone, "desk": Self.desk]
        var chase = try Chase(try #require(screens[name]), agents: agents), since: [String: Double] = [:], longest = 0.0, held = 0.0, now = 0.0
        let field = chase.sight.field
        var stood = (from: Float(0), to: Float(0), since: 0.0), longestStood = 0.0
        func watch(_ war: HuntWar) {
            now += 1.0 / 60
            stood = (min(stood.from, war.tiger.at.x), max(stood.to, war.tiger.at.x), stood.since)
            if stood.to - stood.from > 1.2 { stood = (war.tiger.at.x, war.tiger.at.x, now) }
            longestStood = max(longestStood, now - stood.since)
            for agent in war.agents {
                let isPinned = field.reach(at: agent.gait.at.z, half: 0.5) - abs(agent.x) < 0.35 && abs(agent.x - war.tiger.at.x) < 1.9 && abs(agent.gait.at.z - war.tiger.at.z) < 1.2
                guard isPinned else { since[agent.id] = nil; continue }
                held += 1.0 / 60
                longest = max(longest, now - (since[agent.id] ?? now))
                since[agent.id] = since[agent.id] ?? now
            }
        }
        for round in 0..<20 {
            let outcome: AgentOutcome = round % 3 == 0 ? .done : .running
            chase.go(6, (0..<agents).map { Self.tile($0, steps: round % 4 == 3 ? [] : [Self.call(round / 3 + $0, outcome)]) }, each: watch)
        }
        #expect(longest < 1.6 && longestStood < 9, "\(longest) \(longestStood)")
    }

    @Test("opened up nobody stands in front of anybody for long", arguments: [2, 4, 6], [Self.phone, Self.desk])
    func openly(agents: Int, screen: ColosseumScreen) throws {
        var chase = try Chase(screen, agents: agents), frames = 0, hidden = 0
        let tiles = (0..<agents).map { Self.tile($0) }, camera = chase.sight.camera
        chase.go(4, tiles)
        chase.go(40, tiles) { war in
            frames += 1
            let seen = war.agents.filter { $0.slip == nil && $0.hero.act.move != .dash }.map { camera.sees($0.gait.at) }
            for (n, one) in seen.enumerated() where seen.dropFirst(n + 1).contains(where: { abs($0.x - one.x) < 0.45 * min($0.unit, one.unit) && abs($0.y - one.y) < 0.5 * min($0.unit, one.unit) }) {
                hidden += 1
                break
            }
        }
        #expect(Double(hidden) / Double(frames) < 0.12, "\(hidden) of \(frames)")
    }

    @Test("an agent in the small window is large enough to know, and the tiger is a little larger", arguments: [1, 2, 3, 5, 8])
    func sizes(agents: Int) throws {
        let chase = try Chase(Self.strip, agents: agents)
        #expect(chase.sight.near >= 20, "\(chase.sight.near)")
        #expect(HuntField.tiger > HuntField.agent && HuntField.tiger < HuntField.agent * 1.6)
    }

    @Test("nobody leaves the ground there is, on either kind of screen", arguments: [true, false])
    func stays(isStrip: Bool) throws {
        var chase = try Chase(isStrip ? Self.strip : Self.phone, agents: 5)
        let field = chase.sight.field
        chase.go(3, (0..<5).map { Self.tile($0) })
        chase.go(40, (0..<5).map { Self.tile($0) }) { war in
            #expect(abs(war.tiger.at.x) <= field.reach(at: war.tiger.at.z, half: 0) + 0.1)
            for agent in war.agents { #expect(abs(agent.x) <= field.reach(at: agent.gait.at.z, half: 0) + 0.35, "\(agent.x)") }
        }
    }

    @Test("the tiger lands a blow for a call that failed, and for nothing else")
    func onlyFailuresHurt() throws {
        var chase = try Chase(Self.phone, agents: 2), landed = 0, last = -1.0
        func count(_ war: HuntWar) {
            for claw in war.claws where claw.lands && claw.time > last { (landed, last) = (landed + 1, claw.time) }
        }
        chase.go(25, [Self.tile(0, steps: [Self.call(1, .running)]), Self.tile(1)], each: { count($0) })
        #expect(landed == 0)
        chase.go(20, [Self.tile(0, steps: [Self.call(1, .failed)]), Self.tile(1)], each: { count($0) })
        #expect(landed == 1)
        #expect(chase.war.agents.first { $0.id == "0" }?.owes == nil)
    }

    @Test("sessions of one model are told apart by their colours, and keep them")
    func twins() throws {
        var chase = try Chase(Self.strip, agents: 4)
        chase.go(1, (0..<4).map { Self.tile($0) })
        let first = Dictionary(uniqueKeysWithValues: chase.war.agents.map { ($0.id, $0.hero.dye) })
        #expect(Set(first.values).count == 4 && first["0"] == 0)
        chase.go(3, [0, 2, 3].map { Self.tile($0) })
        chase.go(1, [0, 2, 3, 4].map { Self.tile($0) })
        let next = Dictionary(uniqueKeysWithValues: chase.war.agents.map { ($0.id, $0.hero.dye) })
        #expect(["0", "2", "3"].allSatisfy { next[$0] == first[$0] } && Set(next.values).count == 4)
    }

    @Test("a film is shown with no more pictures than are worth having, and what comes next is known round its end", arguments: [30.0, 72])
    func fineness(most: Double) throws {
        let reels = try #require(TigerReels.shared)
        for clip in TigerClip.allCases {
            let reel = reels[clip], step = reel.step(most: most), last = reel.frames.count - 1
            #expect(Double(last / step) / reel.length < most * 1.5, "\(clip)")
            for time in stride(from: 0, through: reel.length, by: reel.length / 97) {
                let place = reel.place(at: time, step: step)
                #expect(place.next > place.index && place.index % step == 0 && (0...1).contains(place.share), "\(clip) \(time)")
            }
            var play = TigerPlay()
            play.most = most
            play.begin(clip, facing: 1, of: reels, cuts: true)
            var known: Set<TigerShot> = [play.view(of: reels).from, play.view(of: reels).to]
            for _ in 0..<200 {
                let view = play.view(of: reels)
                #expect(known.contains(view.from) && known.contains(view.to), "\(clip) \(view.from.index) \(view.to.index)")
                #expect(reels.reach(of: view) >= 0)
                known.formUnion(play.coming(4, of: reels))
                play.go(1 / most, rate: 1, of: reels)
            }
        }
        #expect(reels[.gallop].step(most: 72) == 2 && reels[.gallop].step(most: 30) == 4 && reels[.stalk].step(most: 30) == 1)
        let shot = TigerShot(clip: .gallop, index: 4), whole = try #require(reels.pixels(of: shot, isSmall: false)), half = try #require(reels.pixels(of: shot, isSmall: true))
        #expect(half.width < whole.width && half.width * half.height * 3 < whole.width * whole.height && whole.skin.count == whole.pelt.count * 2 && whole.pelt.count == whole.ways.count * 4)
    }

    @Test("films that come after the sessions did have the tiger stand among them, and after that nobody is moved")
    func lateFilms() throws {
        var chase = try Chase(Self.strip, agents: 3)
        let films = chase.war.reels, tiles = (0..<3).map { Self.tile($0) }
        chase.war.reels = nil
        chase.go(0.5, tiles)
        chase.war.equip(nil)
        #expect(chase.war.reels == nil)
        chase.war.equip(films)
        #expect(chase.war.reels != nil && chase.war.tiger.mood == .ready)
        chase.go(2, tiles)
        let places = chase.war.agents.map(\.x)
        chase.war.equip(films)
        #expect(chase.war.agents.map(\.x) == places)
    }

    @Test("a machine that reads the films slower than the tiger moves still sees it move")
    func slowReader() async throws {
        let reels = try #require(TigerReels.shared), stage = TigerStage()
        var play = TigerPlay(), frame = ColosseumFrame(), seen: [TigerStage.Showing] = [], pictures = 0
        play.begin(.gallop, facing: 1, of: reels, cuts: true)
        for _ in 0..<4000 where seen.count < 6 {
            frame.clear()
            let shown = stage.send(play.view(of: reels), of: reels, coming: play.coming(4, of: reels), into: &frame)
            if !frame.pictures.isEmpty, let shown { seen.append(shown) }
            pictures += frame.pictures.count
            play.go(reels[.gallop].length * 0.37, rate: 1, of: reels)
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(seen.count == 6 && pictures >= 12, "\(seen.count) of 6")
    }

    @Test("a small window reads every picture of the tiger once, and has no more to read however long it stands there")
    func readOnce() throws {
        let reels = try #require(TigerReels.shared), stage = TigerStage(isPatient: true)
        stage.isSmall = true
        let clips = TigerClip.allCases
        var frame = ColosseumFrame(), rounds: [Int] = []
        for stride in [1, 3, 7] {
            var sent = 0
            for turn in clips.indices {
                let clip = clips[turn * stride % clips.count]
                var play = TigerPlay()
                play.most = 30
                play.begin(clip, facing: 1, of: reels, cuts: true)
                for _ in 0..<Int(reels[clip].length * 30) {
                    frame.clear()
                    #expect(stage.send(play.view(of: reels), of: reels, coming: play.coming(4, of: reels), into: &frame) != nil)
                    sent += frame.pictures.count / 3
                    play.go(1.0 / 30, rate: 1, of: reels)
                }
            }
            rounds.append(sent)
        }
        #expect(rounds[0] > 200 && rounds[1] + rounds[2] < 12, "\(rounds)")
    }

    @Test("a call that came back is a blow at the tiger")
    func theyFightBack() throws {
        var chase = try Chase(Self.phone, agents: 1), heavy: Set<UInt64> = []
        chase.go(3, [Self.tile(0, steps: [Self.call(1, .running)])])
        chase.go(8, [Self.tile(0, steps: [Self.call(1, .done)])]) { war in
            for strike in war.strikes where strike.weight > 0.3 { heavy.insert(strike.seed) }
        }
        #expect(!heavy.isEmpty)
    }

    @Test("with nobody at work the tiger lies down and sleeps, and wakes for the first who is")
    func sleeps() throws {
        var chase = try Chase(Self.phone, agents: 1)
        chase.go(3, [Self.tile(0)])
        #expect(chase.war.tiger.isUp)
        chase.go(30, [])
        #expect(chase.war.tiger.mood == .asleep)
        chase.go(8, [Self.tile(1)])
        #expect(chase.war.tiger.isUp)
    }
}
