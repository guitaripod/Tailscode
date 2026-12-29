import CodingAgentKit
import Foundation

/// The Colosseum's demo: six fictional sessions from six makers at six efforts, each going through a
/// day's work of its own. Some calls take a moment and some a while, one agent asks, one is kept
/// waiting by its provider, one has helpers out, calls fail and turns end both ways, and a finished
/// one is followed by a fresh session. It is read through the same `AgentBoard.read` and
/// `AgentWall.read` the tower feeds, so the war it shows is the war real work makes.
extension AgentDemo {
    /// Seconds between the demo's beats; a client reads the wall again on each.
    public static let colosseumBeat = 1.0

    fileprivate enum Deed {
        case read(String)
        case grep(String)
        case edit(String, Int, Int)
        case write(String, Int)
        case shell(String)
        case web(String)
        case task(String)
        case skill(String)
        /// So many of the plan's items are done.
        case plan(Int)
        case think
        case ask(String)
        /// The provider keeps it waiting.
        case wait
    }

    fileprivate struct Cue {
        var deed: Deed
        var beats: Int
        var fails: Bool

        init(_ deed: Deed, _ beats: Int = 1, fails: Bool = false) {
            self.deed = deed
            self.beats = beats
            self.fails = fails
        }
    }

    fileprivate struct Player {
        let id: String
        /// The chat of the demo's world it stands for.
        let chat: String
        let title: String
        let model: String
        let effort: String
        /// How far into its work it is when the curtain goes up, and how long it had been at it before.
        let head: Int
        let since: TimeInterval
        var machine = "studio"
        let fill: Double
        let plan: [String]
        let said: String
        let ending: AgentFinish.Outcome?
        var helpers: [(title: String, from: Int, to: Int)] = []
        var background: String?
        let cues: [Cue]

        var length: Int { cues.reduce(0) { $0 + $1.beats } }
    }

    private static let company: [Player] = [
        Player(
            id: "fable", chat: "demo-c1", title: "Fix reconnect test", model: "claude-fable-5", effort: "max", head: 9, since: 540, fill: 0.34,
            plan: ["Find where it flakes", "Fix the retry timer", "Cover the teardown race", "Run the whole suite", "Write down why"],
            said: "The retry timer can fire after the socket is torn down, so the backoff has to cancel it first.", ending: .done,
            helpers: [("Explore", 4, 26), ("Test runner", 12, 34), ("Review", 20, 40)], background: nil,
            cues: [
                Cue(.plan(0)), Cue(.read("Reconnect/Backoff.swift")), Cue(.grep("retry"), 2), Cue(.plan(1)), Cue(.think, 3),
                Cue(.edit("Backoff.swift", 48, 11)), Cue(.shell("swift test --filter Reconnect"), 7), Cue(.edit("Socket.swift", 14, 6)), Cue(.plan(2)),
                Cue(.task("Explore the teardown paths"), 4), Cue(.edit("ReconnectTests.swift", 96, 4)), Cue(.think, 2),
                Cue(.shell("swift test --parallel"), 9), Cue(.plan(4)), Cue(.write("Notes.md", 22)), Cue(.shell("git commit -am \"Cancel the timer first\""), 2),
            ]),
        Player(
            id: "codex", chat: "demo-o2", title: "Landing page refresh", model: "gpt-5.1-codex", effort: "high", head: 4, since: 170, fill: 0.52, plan: ["Hero", "Pricing", "Footer"],
            said: "The hero now loads its picture first, and the footer keeps to one column on a phone.", ending: nil,
            cues: [
                Cue(.plan(1)), Cue(.edit("footer.css", 31, 18)), Cue(.read("index.html")), Cue(.edit("index.html", 9, 2)), Cue(.shell("npm run build"), 5),
                Cue(.web("developer.apple.com"), 3), Cue(.edit("hero.tsx", 64, 40)), Cue(.shell("npm run lint"), 3, fails: true), Cue(.think, 2),
                Cue(.edit("hero.tsx", 3, 3)), Cue(.shell("npm run lint"), 3), Cue(.plan(2)), Cue(.grep("breakpoint"), 2), Cue(.edit("pricing.css", 120, 22)),
            ]),
        Player(
            id: "opus", chat: "demo-c2", title: "CI migration", model: "claude-opus-5", effort: "xhigh", head: 13, since: 1490, fill: 0.71,
            plan: ["Map the old jobs", "Port the matrix", "Cache the builds", "Try it on a branch"],
            said: "Every job is ported. The deploy step needs your word before I start it.", ending: nil,
            cues: [
                Cue(.read("ci.yml")), Cue(.plan(1)), Cue(.edit("deploy.yml", 18, 44)), Cue(.shell("actionlint"), 3), Cue(.think, 3), Cue(.edit("matrix.yml", 40, 0)),
                Cue(.plan(2)), Cue(.shell("git push origin ci-migration"), 3), Cue(.ask("gh workflow run deploy.yml --ref ci-migration"), 14), Cue(.shell("gh run watch"), 9), Cue(.plan(3)),
            ]),
        Player(
            id: "gemini", chat: "demo-o4", title: "Docs pass", model: "gemini-3-pro", effort: "high", head: 2, since: 60, fill: 0.22, plan: [],
            said: "Two pages still describe the old setup. Rewriting both from the code.", ending: .failed,
            cues: [
                Cue(.web("swift.org"), 2), Cue(.read("README.md")), Cue(.write("Setup.md", 140)), Cue(.edit("README.md", 26, 31)), Cue(.skill("docs"), 2), Cue(.think, 4),
                Cue(.write("Streaming.md", 88)), Cue(.shell("npx markdownlint docs"), 4), Cue(.edit("Setup.md", 12, 7)), Cue(.web("docs.github.com"), 3),
                Cue(.shell("npm run docs:check"), 5, fails: true),
            ]),
        Player(
            id: "qwen", chat: "demo-o3", title: "Index rebuild", model: "qwen3-coder:30b", effort: "think", head: 6, since: 2700, machine: "homelab", fill: 0.12, plan: [],
            said: "Rebuilding the index in place takes about four minutes; reads keep working meanwhile.", ending: nil, background: "make index",
            cues: [
                Cue(.shell("make index"), 16), Cue(.read("query.sql")), Cue(.edit("query.sql", 6, 2)), Cue(.think, 3), Cue(.shell("cargo build --release"), 11),
                Cue(.edit("index.rs", 72, 15)), Cue(.shell("cargo test"), 6),
            ]),
        Player(
            id: "deep", chat: "demo-o1", title: "Parser rewrite", model: "deepseek-reasoner", effort: "medium", head: 11, since: 830, machine: "homelab", fill: 0.60,
            plan: ["Tokenise", "Parse", "Recover from errors", "Port the tests", "Delete the old one", "Measure"],
            said: "The new parser reads every fixture. Error recovery is next.", ending: nil, helpers: [("Fixtures", 6, 24)],
            cues: [
                Cue(.plan(2)), Cue(.edit("Parser.swift", 210, 160)), Cue(.shell("swift build"), 5), Cue(.wait, 7), Cue(.edit("Tokens.swift", 33, 8)), Cue(.think, 3),
                Cue(.shell("swift test"), 6), Cue(.plan(3)), Cue(.grep("fatalError"), 2), Cue(.edit("Recovery.swift", 58, 0)), Cue(.task("Port the fixtures"), 4),
            ]),
    ]

    /// `wall` with everybody on it of the first one's model, as with somebody who only ever runs one.
    public static func twins(_ wall: AgentWall) -> AgentWall {
        var worn = wall
        for index in worn.tiles.indices { worn.tiles[index].crest = wall.tiles[0].crest }
        return worn
    }

    /// The demo's wall at `beat`, for the first `agents` of the company.
    public static func colosseumWall(now: Date, beat: Int, agents: Int = 6, previous: AgentWall? = nil) -> AgentWall {
        AgentWall.read(
            board: colosseumBoard(now: now, beat: beat, agents: agents), hour: nil, now: now, previous: previous)
    }

    /// The same with `helpers` more out for every one of them that is at work, for how an army of any size looks.
    public static func colosseumWall(now: Date, beat: Int, agents: Int, helpers: Int, previous: AgentWall? = nil) -> AgentWall {
        var wall = colosseumWall(now: now, beat: beat, agents: agents, previous: previous)
        guard helpers > 0 else { return wall }
        wall.tiles = wall.tiles.map { tile in
            guard tile.state == .working || tile.state == .thinking else { return tile }
            var tile = tile
            tile.workers += (0..<helpers).map { n in
                WallWorker(
                    id: "\(tile.id)/helper-\(n)", kind: .agent, title: "Helper \(n + 1)", words: "", state: .working, startedAt: now.addingTimeInterval(-Double(n) - 20),
                    stateSince: now, todosDone: 0, todosTotal: 0, toolCount: nil, fade: 0)
            }
            return tile
        }
        return wall
    }

    /// The board that wall is read from, for a client that answers its asks as it would a real one's.
    public static func colosseumBoard(now: Date, beat: Int, agents: Int = 6) -> AgentBoard {
        colosseumBoard(now: now, beat: beat, agents: agents, told: ColosseumTold())
    }

    fileprivate static func colosseumBoard(now: Date, beat: Int, agents: Int = 6, told: ColosseumTold) -> AgentBoard {
        let cast = colosseumCast(now: now, beat: beat, agents: agents, told: told)
        return AgentBoard.read(sources: cast.sources, finished: cast.finished, now: now)
    }

    /// What is known of one of them at `beat`, for the closer look at it; one that has finished is
    /// known as it was when it did.
    public static func colosseumFacts(_ key: String, now: Date, beat: Int, agents: Int = 6) -> AgentFacts? {
        colosseumFacts(key, now: now, beat: beat, agents: agents, told: ColosseumTold())
    }

    fileprivate static func colosseumFacts(_ key: String, now: Date, beat: Int, agents: Int = 6, told: ColosseumTold) -> AgentFacts? {
        let cast = colosseumCast(now: now, beat: beat, agents: agents, told: told)
        if let here = cast.sources.first(where: { $0.entry.profileID + "/" + $0.entry.session.id == key }) { return here.facts }
        guard let finish = cast.finished.first(where: { $0.id == key }),
            let player = company.first(where: { finish.sessionID.hasPrefix($0.id + "-") })
        else { return nil }
        return player.source(id: finish.sessionID, phase: player.length - 1, now: now, refused: told.refused, ended: finish.endedAt).facts
    }

    /// The chat of the demo's world that a fighter's `session` stands for, so opening it there leads
    /// somewhere; nil for every other session.
    public static func chat(behind session: String) -> String? { company.first { session.hasPrefix($0.id + "-") }?.chat }

    /// What whoever watches the demo's war has told its agents: how much of its script each has been
    /// moved on by an answer, and the asks that were refused.
    struct ColosseumTold: Sendable {
        fileprivate(set) var moved: [String: Int] = [:]
        fileprivate(set) var refused: Set<String> = []

        /// Has the agent behind `key` go on from what it asks at `beat`: to what it wanted to do when it
        /// may, to thinking about it for as long when it may not. One that asks nothing is left alone.
        mutating func answer(_ key: String, allow: Bool, beat: Int) {
            guard let player = company.first(where: { key.contains("/" + $0.id + "-") }) else { return }
            let place = player.place(beat: beat, moved: moved[player.id, default: 0])
            var at = 0
            for (n, cue) in player.cues.enumerated() {
                defer { at += cue.beats }
                guard case .ask = cue.deed, (at..<at + cue.beats).contains(place.phase) else { continue }
                moved[player.id, default: 0] += at + cue.beats - place.phase
                if !allow { refused.insert("\(player.id)-\(place.turn)-\(n)") }
            }
        }
    }

    /// Whoever of the company is at work at `beat`, and who has just finished.
    static func colosseumCast(
        now: Date, beat: Int, agents: Int, told: ColosseumTold = ColosseumTold()
    ) -> (sources: [AgentSource], finished: [AgentFinish]) {
        var sources: [AgentSource] = []
        var finished: [AgentFinish] = []
        for player in company.prefix(agents) {
            let rests = player.rests
            let (turn, phase) = player.place(beat: beat, moved: told.moved[player.id, default: 0])
            let id = "\(player.id)-\(turn)"
            if let ending = player.ending {
                let last = phase >= player.length ? (id, phase - player.length) : ("\(player.id)-\(turn - 1)", phase + rests)
                if phase >= player.length || (turn > 0 && ending != .failed) {
                    var finish = ended(
                        last.0, player.title, machine: player.machine, ending, at: now.addingTimeInterval(-Double(last.1) * colosseumBeat),
                        lasting: player.since + Double(player.length) * colosseumBeat, tools: player.cues.count,
                        reason: ending == .failed ? "The docs check failed twice." : nil)
                    finish.brief = WallBrief(said: player.said, files: finish.brief.files)
                    let entry = player.entry(id: last.0, now: now)
                    finish.crest = AgentCrest.read(entry)
                    finish.chip = ModelBadge.chip(for: entry)
                    finished.append(finish)
                }
                if phase >= player.length { continue }
            }
            sources.append(player.source(id: id, phase: phase, now: now, refused: told.refused))
        }
        return (sources, finished.filter { $0.endedAt <= now })
    }
}

extension AgentDemo.Player {
    fileprivate func entry(id: String, now: Date) -> SessionEntry {
        AgentDemo.entry(
            id, title, profile: machine == "homelab" ? AgentDemo.homelab : AgentDemo.studio, machine: machine, now: now, model: model, effort: effort)
    }

    /// Beats between one of its sessions and the next.
    fileprivate var rests: Int { ending == nil ? 0 : 7 }

    /// Which of its sessions it is in at `beat`, and how far.
    fileprivate func place(beat: Int, moved: Int) -> (turn: Int, phase: Int) {
        let age = max(0, beat + head + moved), whole = length + rests
        return (age / whole, age % whole)
    }

    fileprivate func source(id: String, phase: Int, now: Date, refused: Set<String>, ended: Date? = nil) -> AgentSource {
        let last = ended ?? now
        var calls: [ToolCall] = []
        var at = 0
        var asks: (request: PermissionRequest, since: Date)?
        var retry: TurnRetry?
        for (n, cue) in cues.enumerated() where at <= phase {
            let isLive = ended == nil && phase < at + cue.beats
            let status: ToolStatus = isLive ? .running : (cue.fails ? .error : .completed)
            let since = now.addingTimeInterval(-Double(phase - at) * AgentDemo.colosseumBeat)
            let callID = "\(id)-\(n)"
            defer { at += cue.beats }
            if refused.contains("\(id)-\(n - 1)") { continue }
            switch cue.deed {
            case .think: break
            case .wait: if isLive { retry = TurnRetry(attempt: 1 + (phase - at) / 3, reason: "Overloaded") }
            case .ask(let command):
                calls.append(
                    AgentDemo.call(callID, "Bash", ["command": .string(command)], isLive ? .pending : (refused.contains(callID) ? .error : .completed)))
                if isLive {
                    asks = (PermissionRequest(id: "perm-" + callID, sessionID: id, title: "Bash", toolName: "Bash"), since)
                }
            default: calls.append(call(cue.deed, callID, status))
            }
        }
        var state = AgentDemo.conversation(
            title.lowercased(), calls, status: ended == nil ? .running : .idle, now: last, permissions: asks.map { [$0.request] } ?? [], retry: retry,
            fill: min(0.93, fill + 0.007 * Double(phase)), saying: said, ago: since + Double(phase) * AgentDemo.colosseumBeat)
        let helpers = helpers.enumerated().filter { ended == nil && phase >= $0.element.from && phase < $0.element.to }.map { n, helper in
            SubagentSummary(
                id: "\(id)-helper-\(n)", title: helper.title, updatedAt: now, isActive: true,
                startedAt: now.addingTimeInterval(-Double(phase - helper.from) * AgentDemo.colosseumBeat), toolCount: phase - helper.from + 1,
                currentTool: ["Read", "Bash", "Grep"][(phase / 3 + n) % 3], todosDone: min(5, (phase - helper.from) / 4), todosTotal: 6,
                currentTodo: ["reading the retry paths", "running the socket tests", "following the callers"][(phase / 4 + n) % 3])
        }
        if let ended, let said = state.messages.indices.last {
            state.messages[said].isStreaming = false
            state.messages[said].completedAt = ended
        }
        if ended == nil, let background { state.backgroundWork = BackgroundWork(tasks: 1, task: background, since: now.addingTimeInterval(-90 - Double(phase))) }
        return AgentDemo.source(
            id, title, profile: machine == "homelab" ? AgentDemo.homelab : AgentDemo.studio, machine: machine, state: state, agents: ended == nil ? helpers + crowd(id, now: now) : helpers, seen: asks.map { [$0.request.id: $0.since] } ?? [:], effort: effort, model: model, now: now)
    }

    /// So many helpers more for each of them, for how an army of any size runs on a real machine:
    /// `TAILSCODE_COLOSSEUM_HELPERS=<count>`.
    private func crowd(_ id: String, now: Date) -> [SubagentSummary] {
        #if DEBUG
            (0..<Self.crowds).map { n in
                SubagentSummary(
                    id: "\(id)-more-\(n)", title: "Helper \(n + 1)", updatedAt: now, isActive: true, startedAt: now.addingTimeInterval(-60), toolCount: 1, currentTool: "Read", todosDone: 0,
                    todosTotal: 0, currentTodo: nil)
            }
        #else
            []
        #endif
    }

    #if DEBUG
        private static let crowds = max(0, min(60, ProcessInfo.processInfo.environment["TAILSCODE_COLOSSEUM_HELPERS"].flatMap(Int.init) ?? 0))
    #endif

    private func call(_ deed: AgentDemo.Deed, _ id: String, _ status: ToolStatus) -> ToolCall {
        func lines(_ count: Int, _ word: String) -> JSONValue { .string((0..<max(1, count)).map { "\(word) \($0)" }.joined(separator: "\n")) }
        switch deed {
        case .read(let path): return AgentDemo.call(id, "Read", ["file_path": .string("/repo/" + path)], status)
        case .grep(let word): return AgentDemo.call(id, "Grep", ["pattern": .string(word)], status)
        case .edit(let path, let added, let removed):
            return AgentDemo.call(
                id, "Edit", ["file_path": .string("/repo/" + path), "old_string": lines(removed, "old"), "new_string": lines(added, "new")], status)
        case .write(let path, let count): return AgentDemo.call(id, "Write", ["file_path": .string("/repo/" + path), "content": lines(count, "line")], status)
        case .shell(let command): return AgentDemo.call(id, "Bash", ["command": .string(command)], status)
        case .web(let host): return AgentDemo.call(id, "WebFetch", ["url": .string("https://" + host + "/docs")], status)
        case .task(let words): return AgentDemo.call(id, "Task", ["description": .string(words), "subagent_type": .string("Explore")], status)
        case .skill(let name): return AgentDemo.call(id, "Skill", ["skill": .string(name)], status)
        case .plan(let done):
            return AgentDemo.call(
                id, "TodoWrite",
                [
                    "todos": .array(
                        plan.enumerated().map { n, item in
                            .object([
                                "content": .string(item), "activeForm": .string(item),
                                "status": .string(n < done ? "completed" : (n == done ? "in_progress" : "pending")),
                            ])
                        })
                ], status)
        case .think, .ask, .wait: return AgentDemo.call(id, "Bash", [:], status)
        }
    }
}

/// The demo's war as somebody watches it: its cast going on since `base`, each of them on from what it
/// asks as soon as it is answered. A recording that is played back faster has its beats come `pace`
/// times slower.
public final class AgentDemoWar: @unchecked Sendable {
    private let base: Date
    private let beat: Double
    private let lock = NSLock()
    private var told = AgentDemo.ColosseumTold()

    public init(since base: Date, pace: Double = 1) {
        self.base = base
        beat = AgentDemo.colosseumBeat * pace
    }

    /// Its board, said again on each of its beats.
    public func boards() -> AsyncStream<AgentBoard> {
        saying { AgentDemo.colosseumBoard(now: $0, beat: $1, told: $2) }
    }

    /// What is known of one of its cast, said again on each of its beats.
    public func facts(_ key: String) -> AsyncStream<AgentFacts?> {
        saying { AgentDemo.colosseumFacts(key, now: $0, beat: $1, told: $2) }
    }

    /// Lets the agent behind `key` do what it asks to, or not.
    public func answer(_ key: String, allow: Bool, now: Date = Date()) {
        lock.withLock { told.answer(key, allow: allow, beat: count(now)) }
    }

    private func count(_ now: Date) -> Int { max(0, Int(now.timeIntervalSince(base) / beat)) }

    private func saying<Element: Sendable>(
        _ says: @escaping @Sendable (Date, Int, AgentDemo.ColosseumTold) -> Element
    ) -> AsyncStream<Element> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let telling = Task.detached { [self] in
                while !Task.isCancelled {
                    let now = Date()
                    continuation.yield(says(now, count(now), lock.withLock { told }))
                    try? await Task.sleep(for: .seconds(beat))
                }
            }
            continuation.onTermination = { _ in telling.cancel() }
        }
    }
}
