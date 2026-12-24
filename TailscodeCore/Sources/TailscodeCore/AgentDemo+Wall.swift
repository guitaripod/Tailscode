import CodingAgentKit
import Foundation

/// The wall the design shows, one scene per mood, read through the same `AgentBoard.read`,
/// `AgentFacts.read` and `AgentWall.read` the live tower feeds. Fictional throughout.
extension AgentDemo {
    public static let attic = "demo-attic"

    /// Every scene the wall can be in, for a screenshot, a tour or a self-test.
    public static func wallScenes(now: Date) -> [(name: String, wall: AgentWall)] {
        [
            ("calm", calmWall(now: now)),
            ("busy", busyWall(now: now)),
            ("attention", attentionWall(now: now)),
            ("alarm", alarmWall(now: now)),
            ("finishing", finishingWall(now: now)),
            ("crowded", crowdedWall(now: now)),
            ("squad", squadWall(now: now)),
            ("makers", makersWall(now: now)),
        ]
    }

    /// The wall with the most going wrong: the alarm scene.
    public static func wall(now: Date) -> AgentWall { alarmWall(now: now) }

    static func read(
        _ sources: [AgentSource], finished: [AgentFinish] = [], hour: AgentHour? = nil, now: Date,
        previous: AgentWall? = nil
    ) -> AgentWall {
        let board = AgentBoard.read(
            sources: sources, finished: finished.filter { $0.endedAt <= now }, now: now)
        return AgentWall.read(board: board, hour: hour, now: now, previous: previous)
    }

    private static func pulse(_ now: Date) -> [Date] {
        (0..<40).map { now.addingTimeInterval(-Double($0) * 1.4) }
    }

    static func conversation(
        _ ask: String, _ calls: [ToolCall], status: BackendStatus = .running, now: Date,
        permissions: [PermissionRequest] = [], retry: TurnRetry? = nil, fill: Double = 0.4,
        saying words: String? = nil, ago: TimeInterval = 400
    ) -> ConversationState {
        var messages = [user(ask, now: now, ago: ago)]
        if !calls.isEmpty || words != nil {
            var answer = turn(calls, now: now, ago: ago - 20, saying: words)
            answer.context = MessageUsage(cacheRead: Int(fill * 200_000))
            messages.append(answer)
        }
        return ConversationState(
            messages: messages, status: status, pendingPermissions: permissions,
            hasLoadedTranscript: true, retry: retry)
    }

    /// Who drives each fictional session and how hard, so a scene shows the wall's figures for
    /// several makers, weights and efforts at once.
    static let cast: [String: (model: String, effort: String?)] = [
        "w": ("claude-fable-5", "max"), "a": ("claude-fable-5", "max"),
        "l": ("gpt-5.1-codex", "high"), "b": ("gpt-5.1-codex", "high"),
        "t": ("claude-haiku-5", "low"), "e": ("claude-haiku-5", "low"),
        "r": ("claude-sonnet-5", "medium"), "rel": ("claude-sonnet-5", "medium"),
        "ask": ("gpt-5.1-codex", "xhigh"), "c": ("claude-opus-5", "xhigh"),
        "doc": ("gemini-3-pro", "high"), "d": ("gemini-3-pro", "high"),
        "idx": ("qwen3-coder:30b", "think"), "f": ("qwen3-coder:30b", "think"),
        "bak": ("grok-4-fast", "low"),
        "m1": ("mistral-large", "high"), "m2": ("deepseek-reasoner", "max"), "m3": ("llama-4-70b", "medium"),
        "m4": ("kimi-k2", "low"), "m5": ("grok-4", "xhigh"), "m6": ("hunyuan-turbo", "none"),
    ]

    static func source(
        _ id: String, _ title: String, profile: String = studio, machine: String = "studio",
        state: ConversationState, agents: [SubagentSummary] = [], beating: Bool = true,
        seen: [String: Date] = [:], reachable: Bool = true, unread: Bool = false, idleFor: TimeInterval = 0,
        effort: String? = nil, model: String? = nil, now: Date, anchor: Date? = nil
    ) -> AgentSource {
        let part = cast[id]
        let model = model ?? part?.model ?? "claude-opus-5"
        let effort = effort ?? part?.effort
        let entry = entry(
            id, title, profile: profile, machine: machine, now: anchor ?? now,
            active: state.status == .running, updated: idleFor, model: model, effort: effort)
        var facts = AgentFacts.read(
            state: state, agents: agents, seen: seen, stamps: beating ? pulse(now) : [], now: now)
        facts.model = ModelSelection(providerID: "", modelID: model)
        facts.effort = effort
        facts.plan = AgentLine.plan(in: state)
        return AgentSource(entry: entry, facts: facts, reachable: reachable, unread: unread)
    }

    private static func listed(
        _ id: String, _ title: String, profile: String, machine: String, task: String, now: Date
    ) -> AgentSource {
        AgentSource(
            entry: entry(id, title, profile: profile, machine: machine, now: now, active: true, task: task),
            facts: nil, reachable: true, unread: false)
    }

    private static func background(
        _ id: String, _ title: String, task: String, ago: TimeInterval, stalled: Bool = false,
        now: Date, anchor: Date
    ) -> AgentSource {
        var answer = turn(
            [
                call(id + "-b", "Bash", ["command": .string("swift build")], .completed),
                call(id + "-t", "Bash", ["command": .string(task), "run_in_background": .bool(true)], .completed),
            ], now: anchor, ago: ago + 30,
            saying: "The build is clean. Started the whole suite in the background; I'll read the failures the moment it finishes.")
        answer.isStreaming = false
        answer.completedAt = anchor.addingTimeInterval(-ago)
        return source(
            id, title,
            state: ConversationState(
                messages: [user("run the whole suite", now: anchor, ago: ago + 60), answer], status: .idle,
                hasLoadedTranscript: true,
                backgroundWork: BackgroundWork(
                    tasks: 1, task: task, since: anchor.addingTimeInterval(-ago), stalled: stalled)),
            now: now, anchor: anchor)
    }

    static func asking(
        _ id: String, _ title: String, command: String, waited: TimeInterval, now: Date, anchor: Date
    ) -> AgentSource {
        let bash = call("b-" + id, "Bash", ["command": .string(command)], .pending)
        let request = PermissionRequest(id: "perm-" + id, sessionID: id, title: "Bash", toolName: "Bash")
        return source(
            id, title, profile: homelab, machine: "homelab",
            state: conversation("migrate the CI", [bash], now: anchor, permissions: [request]),
            seen: [request.id: anchor.addingTimeInterval(-waited)], now: now, anchor: anchor)
    }

    private static func working(
        _ id: String, _ title: String, profile: String = studio, machine: String = "studio",
        calls: [ToolCall], beating: Bool = true, fill: Double = 0.4, now: Date, anchor: Date
    ) -> AgentSource {
        source(
            id, title, profile: profile, machine: machine,
            state: conversation(title.lowercased(), calls, now: anchor, fill: fill),
            beating: beating, now: now, anchor: anchor)
    }

    static func ended(
        _ id: String, _ title: String, machine: String = "studio", _ outcome: AgentFinish.Outcome,
        at: Date, lasting duration: TimeInterval = 372, tools: Int = 9, reason: String? = nil
    ) -> AgentFinish {
        var finish = AgentFinish(
            id: (machine == "homelab" ? homelab : studio) + "/" + id,
            profileID: machine == "homelab" ? homelab : studio, sessionID: id, title: title,
            machine: machine, outcome: outcome,
            line: AgentFinish.line(
                outcome: outcome, duration: duration, tools: tools, files: 2, failure: reason),
            endedAt: at, unread: outcome != .stopped, reason: reason)
        if outcome == .done {
            finish.brief = WallBrief(
                said: "Staging is on the new build and every health check passes. Nothing else needs doing.",
                files: [
                    WallFile(name: "deploy.yml", added: 4, removed: 1),
                    WallFile(name: "Dockerfile", added: 2, removed: 2),
                ])
        }
        return finish
    }

    static func reading(_ path: String, _ id: String) -> ToolCall {
        call(id, "Read", ["file_path": .string(path)], .completed)
    }

    static func editing(_ path: String, _ id: String) -> ToolCall {
        call(id, "Edit", ["file_path": .string(path), "old_string": .string("a"), "new_string": .string("b\nc")], .running)
    }

    static func running(_ command: String, _ id: String) -> ToolCall {
        call(id, "Bash", ["command": .string(command)], .running)
    }

    private static func calmWall(now: Date) -> AgentWall {
        var log = AgentHourLog()
        log.beginObserving(at: now.addingTimeInterval(-3500))
        let outcomes: [AgentFinish.Outcome] = [
            .done, .done, .stopped, .done, .done, .failed, .done, .stopped, .done,
        ]
        var ledger: [AgentFinish] = []
        for (index, outcome) in outcomes.enumerated() {
            let id = "c\(index)"
            let at = now.addingTimeInterval(-Double(3300 - index * 300))
            log.note(
                id: studio + "/" + id, profileID: studio, sessionID: id, title: "Chat \(id)",
                machine: "studio", phase: .working, at: at.addingTimeInterval(-200))
            log.note(
                id: studio + "/" + id, profileID: studio, sessionID: id, title: "Chat \(id)",
                machine: "studio", phase: nil, at: at)
            log.end(id: studio + "/" + id, outcome: outcome, at: at)
            ledger.append(
                ended(
                    id, ["Deploy check", "Auth flow", "Lint sweep", "Docs pass", "Icon export", "Schema diff", "Typo hunt", "Cache warm", "Release notes"][index],
                    outcome, at: at, reason: outcome == .failed ? "swift build exited with status 1" : nil))
        }
        let makers: [(agent: BrandMark, name: String, maker: BrandMark)] = [
            (.claudeCode, "Claude Code", .claude), (.codex, "Codex", .openAI), (.gemini, "Gemini CLI", .gemini), (.openCode, "opencode", .qwen),
            (.openCode, "opencode", .deepSeek),
        ]
        for index in ledger.indices {
            let one = makers[index % makers.count]
            ledger[index].crest = AgentCrest.dressed(agent: one.agent, name: one.name, maker: one.maker)
        }
        return read([], finished: Array(ledger.suffix(5)), hour: log.hour(now: now), now: now)
    }

    private static func fixing(now: Date) -> ConversationState {
        var fixing = state(now: now)
        fixing.messages[fixing.messages.count - 1].context = MessageUsage(cacheRead: 96_000)
        return fixing
    }

    private static func busyWall(now: Date) -> AgentWall {
        read(
            [
                source(
                    "w", "Fix reconnect test", state: fixing(now: now), agents: agents(now: now),
                    effort: Ultracode.effortLevel, now: now),
                working(
                    "l", "Landing page refresh", profile: homelab, machine: "homelab",
                    calls: [
                        reading("/site/index.html", "l1"),
                        editing("/site/styles/footer.css", "l2"),
                    ], now: now, anchor: now),
                source(
                    "t", "Draft changelog",
                    state: conversation(
                        "draft the changelog", [
                            call("t1", "Bash", ["command": .string("git log --oneline 1.80..HEAD")], .completed),
                            call("t2", "Read", ["file_path": .string("/repo/CHANGELOG.md")], .completed),
                        ], now: now,
                        saying: "Forty-one commits since 1.80. Grouping them by what a person would notice, and leaving the refactors out."), now: now),
                background(
                    "r", "Release notes", task: "swift test --parallel", ago: 1320, now: now, anchor: now),
            ], now: now)
    }

    private static func attentionWall(now: Date) -> AgentWall {
        read(
            [
                asking(
                    "ask", "CI migration", command: "rm -rf build && swift build -c release", waited: 20,
                    now: now, anchor: now),
                working(
                    "w", "Fix reconnect test",
                    calls: [
                        reading("/repo/Tests/ReconnectTests.swift", "w1"),
                        editing("/repo/Sources/Reconnect/Backoff.swift", "w2"),
                    ], now: now, anchor: now),
            ], now: now)
    }

    private static func alarmSources(now: Date, anchor: Date) -> [AgentSource] {
        let retry = TurnRetry(attempt: 2, reason: "The provider is rate limiting requests")
        return [
            asking(
                "ask", "CI migration", command: "rm -rf build && swift build -c release",
                waited: 420, now: now, anchor: anchor),
            source(
                "doc", "Docs translation", profile: homelab, machine: "homelab",
                state: conversation(
                    "translate the docs", [reading("/docs/guide.md", "d1")], now: anchor, retry: retry),
                now: now, anchor: anchor),
            working(
                "idx", "Index rebuild", calls: [running("swift test --filter Index", "i1")],
                beating: false, fill: 0.88, now: now, anchor: anchor),
            source(
                "bak", "Nightly backup", profile: attic, machine: "attic",
                state: conversation(
                    "back up the photos", [running("rsync -a photos/ vault/", "k1")], now: anchor),
                reachable: false, idleFor: 240, now: now, anchor: anchor),
            background(
                "rel", "Release notes", task: "swift test --parallel", ago: 2700, stalled: true,
                now: now, anchor: anchor),
        ]
    }

    private static func alarmWall(now: Date) -> AgentWall {
        let failed = ended(
            "auth", "Auth flow", .failed, at: now.addingTimeInterval(-90),
            reason: "swift build exited with status 1")
        let earlier = now.addingTimeInterval(-135)
        let before = read(
            alarmSources(now: earlier, anchor: now), finished: [failed], now: earlier)
        return read(alarmSources(now: now, anchor: now), finished: [failed], now: now, previous: before)
    }

    private static func finishingWall(now: Date) -> AgentWall {
        read(
            [],
            finished: [
                ended("dep", "Deploy check", .done, at: now.addingTimeInterval(-30), tools: 14),
                ended("lint", "Lint sweep", .stopped, at: now.addingTimeInterval(-50)),
                ended("docs", "Docs pass", .done, at: now.addingTimeInterval(-300)),
                ended("icon", "Icon export", .done, at: now.addingTimeInterval(-780), tools: 6),
                ended(
                    "schema", "Schema diff", machine: "homelab", .stopped,
                    at: now.addingTimeInterval(-1500)),
            ], now: now)
    }

    private static func crew(
        _ id: String, _ title: String, started: TimeInterval, moved: TimeInterval, tool: String,
        todos: (done: Int, total: Int, now: String)? = nil, tools: Int = 4, now: Date
    ) -> SubagentSummary {
        SubagentSummary(
            id: id, title: title, updatedAt: now.addingTimeInterval(-moved), isActive: true,
            startedAt: now.addingTimeInterval(-started), toolCount: tools, currentTool: tool,
            todosDone: todos?.done, todosTotal: todos?.total, currentTodo: todos?.now)
    }

    private static func crewed(
        _ id: String, _ title: String, profile: String = studio, machine: String = "studio",
        calls: [ToolCall], agents: [SubagentSummary], work: BackgroundWork? = nil, now: Date
    ) -> AgentSource {
        var state = conversation(title.lowercased(), calls, now: now)
        state.backgroundWork = work
        return source(id, title, profile: profile, machine: machine, state: state, agents: agents, now: now)
    }

    private static func squadSources(at moment: Date, now: Date, lint: Bool) -> [AgentSource] {
        var fixers = [
            crew(
                "explore", "Explore", started: 190, moved: 4, tool: "Read",
                todos: (4, 6, "reading the retry paths"), tools: 12, now: moment),
            crew("plan", "Plan", started: 75, moved: 9, tool: "Grep", tools: 5, now: moment),
            crew(
                "tests", "Test runner", started: 420, moved: 200, tool: "Bash", tools: 9, now: moment),
        ]
        if lint { fixers.append(crew("lint", "Lint sweep", started: 120, moved: 3, tool: "Glob", now: moment)) }
        return [
            crewed(
                "w", "Fix reconnect test",
                calls: [editing("/repo/Sources/Reconnect/Backoff.swift", "w1")], agents: fixers,
                work: BackgroundWork(
                    tasks: 1, task: "swift test --parallel",
                    since: moment.addingTimeInterval(-2400), stalled: true), now: moment),
            crewed(
                "l", "Landing page refresh", profile: homelab, machine: "homelab",
                calls: [editing("/site/styles/footer.css", "l1")],
                agents: [
                    crew("footer", "Footer styles", started: 50, moved: 2, tool: "Edit", now: moment),
                    crew(
                        "links", "Link check", started: 95, moved: 6, tool: "Bash",
                        todos: (7, 9, "following the redirects"), tools: 18, now: moment),
                ], now: moment),
        ]
    }

    private static func squadWall(now: Date) -> AgentWall {
        let first = now.addingTimeInterval(-24)
        let second = now.addingTimeInterval(-12)
        let before = read(squadSources(at: first, now: now, lint: true), now: first)
        let between = read(
            squadSources(at: second, now: now, lint: false), now: second, previous: before)
        return read(squadSources(at: now, now: now, lint: false), now: now, previous: between)
    }

    /// Six sessions on six makers' models at six efforts, for the figures the other scenes do not show.
    private static func makersWall(now: Date) -> AgentWall {
        read(
            [
                working("m1", "Auth flow", calls: [running("swift build", "m1a")], now: now, anchor: now),
                working(
                    "m2", "Schema diff", profile: homelab, machine: "homelab",
                    calls: [reading("/db/schema.sql", "m2a")], now: now, anchor: now),
                working("m3", "Icon export", calls: [running("make icons", "m3a")], now: now, anchor: now),
                working(
                    "m4", "Typo hunt", profile: homelab, machine: "homelab",
                    calls: [reading("/docs/guide.md", "m4a")], now: now, anchor: now),
                source("m5", "Cache warm", state: conversation("warm the cache", [], now: now), now: now),
                working(
                    "m6", "Lint sweep", calls: [editing("/repo/Sources/Lint/Rules.swift", "m6a")], now: now,
                    anchor: now),
            ], now: now)
    }

    private static func crowdedWall(now: Date) -> AgentWall {
        let sources = [
            crewed(
                "a", "Fix reconnect test",
                calls: [editing("/repo/Sources/Reconnect/Backoff.swift", "a1")],
                agents: [
                    crew("a1", "Explore", started: 190, moved: 4, tool: "Read", now: now),
                    crew("a2", "Plan", started: 75, moved: 9, tool: "Grep", now: now),
                    crew("a3", "Review", started: 40, moved: 2, tool: "Read", now: now),
                    crew("a4", "Docs sweep", started: 30, moved: 15, tool: "Glob", now: now),
                    crew("a5", "Test runner", started: 420, moved: 200, tool: "Bash", now: now),
                ], now: now),
            working(
                "b", "Landing page refresh", profile: homelab, machine: "homelab",
                calls: [editing("/site/styles/footer.css", "b1")], now: now, anchor: now),
            working(
                "c", "Auth flow", calls: [running("swift build", "c1")], now: now, anchor: now),
            working(
                "d", "Docs translation", profile: homelab, machine: "homelab",
                calls: [reading("/docs/guide.md", "d1")], now: now, anchor: now),
            source(
                "e", "Draft changelog", state: conversation("draft the changelog", [], now: now),
                now: now),
            working(
                "f", "Icon export", calls: [running("make icons", "f1")], now: now, anchor: now),
            listed("g", "Schema diff", profile: homelab, machine: "homelab", task: "Comparing tables", now: now),
            listed("h", "Cache warm", profile: studio, machine: "studio", task: "Fetching pages", now: now),
            listed("i", "Typo hunt", profile: studio, machine: "studio", task: "Searching “teh”", now: now),
            listed("j", "Lint sweep", profile: homelab, machine: "homelab", task: "Reading Sources", now: now),
        ]
        return read(sources, now: now)
    }
}
