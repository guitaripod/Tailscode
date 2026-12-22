import CodingAgentKit
import Foundation

/// The board the design shows, built the way the real one is: synthetic sessions and conversations
/// read through `AgentBoard.read`, `AgentFacts.read` and `AgentHourLog`, so a screenshot, a tour
/// and a self-test of any client exercise the same readings the live tower feeds it. Fictional
/// throughout: nothing here is a real machine or a real chat.
public enum AgentDemo {
    public static let studio = "demo-studio"
    public static let homelab = "demo-homelab"

    static func entry(
        _ id: String, _ title: String, profile: String, machine: String, now: Date,
        active: Bool = false, agents: Int? = nil, task: String? = nil, work: BackgroundWork? = nil,
        updated: TimeInterval = 0, model: String? = nil, effort: String? = nil
    ) -> SessionEntry {
        let hand = crew[id] ?? crew[String(id.prefix { $0 != "-" })]
        var session = AgentSession(
            id: id, agentType: hand?.backend ?? .claudeCode, title: title,
            createdAt: now.addingTimeInterval(-7200), updatedAt: now.addingTimeInterval(-updated),
            isActive: active, model: model)
        session.reasoningEffort = effort
        session.activeAgents = agents
        session.agentTask = task
        session.backgroundWork = work
        if let hosted = hand?.hosted {
            session.agentID = hosted.id
            session.agentName = hosted.name
        }
        return SessionEntry(
            profileID: profile, profileName: machine, host: machine,
            backendType: hand?.backend ?? .claudeCode, session: session)
    }

    /// Which agent each fictional session is with, where it is not the machine's own Claude Code:
    /// opencode and Oh My Pi machines, and Codex, Hermes, Gemini CLI and Goose hosted beside them,
    /// each with a model it would plausibly run, so every screenshot of a board or a wall shows the
    /// different programs it is built to tell apart.
    private static let crew: [String: (backend: AgentType, hosted: (id: String, name: String)?)] = [
        "ask": (.claudeCode, ("codex-acp", "Codex")),
        "l": (.openCode, nil), "b": (.openCode, nil), "idx": (.openCode, nil), "f": (.openCode, nil),
        "r": (.claudeCode, ("hermes", "Hermes")), "rel": (.claudeCode, ("hermes", "Hermes")),
        "d": (.claudeCode, ("gemini", "Gemini CLI")), "doc": (.claudeCode, ("gemini", "Gemini CLI")),
        "bak": (.claudeCode, ("goose", "Goose")),
        "m1": (.openCode, nil), "m2": (.openCode, nil), "m3": (.claudeCode, ("goose", "Goose")),
        "m4": (.claudeCode, ("hermes", "Hermes")), "m5": (.omp, nil), "m6": (.openCode, nil),
        "codex": (.claudeCode, ("codex-acp", "Codex")), "opus": (.omp, nil), "gemini": (.claudeCode, ("gemini", "Gemini CLI")),
        "qwen": (.openCode, nil), "deep": (.openCode, nil),
    ]

    static func user(_ text: String, now: Date, ago: TimeInterval) -> ChatMessage {
        ChatMessage(
            id: "u-" + text, role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "p", kind: .text(text))], createdAt: now.addingTimeInterval(-ago))
    }

    static func turn(
        _ calls: [ToolCall], now: Date, ago: TimeInterval, saying words: String? = nil
    ) -> ChatMessage {
        ChatMessage(
            id: "a-" + (calls.first?.id ?? "x"), role: .assistant, agentType: .claudeCode,
            parts: (words.map { [MessagePart(id: "said", kind: .text($0))] } ?? [])
                + calls.map { MessagePart(id: "p-" + $0.id, kind: .tool($0)) },
            createdAt: now.addingTimeInterval(-ago), isStreaming: true, providerID: "anthropic",
            modelID: "claude-opus-5", reasoningEffort: "xhigh")
    }

    static func call(
        _ id: String, _ name: String, _ input: [String: JSONValue], _ status: ToolStatus
    ) -> ToolCall {
        ToolCall(id: id, name: name, status: status, input: .object(input))
    }

    /// The conversation of the working agent the peek opens on.
    public static func state(now: Date) -> ConversationState {
        let calls = [
            call("c1", "Grep", ["pattern": .string("jitter")], .completed),
            call("c2", "Read", ["file_path": .string("/repo/Tests/ReconnectTests.swift")], .completed),
            call("c3", "Bash", ["command": .string("swift test")], .error),
            call(
                "c4", "Edit",
                [
                    "file_path": .string("/repo/Sources/Reconnect/Backoff.swift"),
                    "old_string": .string("a\nb\nc"),
                    "new_string": .string("1\n2\n3\n4\n5\n6\n7\n8\n9"),
                ], .running),
        ]
        let plan = call(
            "plan", "TodoWrite",
            [
                "todos": .array(
                    [
                        ("Find where the reconnect test flakes", "Finding where the reconnect test flakes", "completed"),
                        ("Fix the retry timer", "Fixing the retry timer", "in_progress"),
                        ("Run the whole suite", "Running the whole suite", "pending"),
                        ("Write down why it flaked", "Writing down why it flaked", "pending"),
                    ].map {
                        .object([
                            "content": .string($0.0), "activeForm": .string($0.1), "status": .string($0.2),
                        ])
                    })
            ], .completed)
        return ConversationState(
            messages: [
                user("plan the flake hunt", now: now, ago: 900), turn([plan], now: now, ago: 880),
                user("why does the reconnect test flake?", now: now, ago: 252),
                turn(
                    calls, now: now, ago: 240,
                    saying: "The flake is a race: the retry timer can fire after the socket is torn down. Making the backoff cancel it first."),
            ],
            status: .running, hasLoadedTranscript: true,
            backgroundWork: BackgroundWork(tasks: 1, task: "swift test", since: now.addingTimeInterval(-120)))
    }

    public static func agents(now: Date) -> [SubagentSummary] {
        [
            SubagentSummary(
                id: "explore", title: "Explore", updatedAt: now, isActive: true,
                startedAt: now.addingTimeInterval(-90), toolCount: 12, currentTool: "Read",
                todosDone: 4, todosTotal: 6, currentTodo: "reading the retry paths")
        ]
    }

    public static func facts(now: Date) -> AgentFacts {
        let stamps = (0..<40).map { now.addingTimeInterval(-Double($0) * 1.4) }
        let state = state(now: now)
        var facts = AgentFacts.read(
            state: state, agents: agents(now: now),
            seen: ["c1": now.addingTimeInterval(-60), "c2": now.addingTimeInterval(-28), "c3": now.addingTimeInterval(-14), "c4": now.addingTimeInterval(-2)],
            stamps: stamps, now: now)
        facts.plan = AgentLine.plan(in: state)
        facts.told = NeuralGistLine(
            title: Localized.text("Steadying the reconnect test"),
            sentence: Localized.text(
                "Found the retry timer firing before the socket closed, moved the backoff behind the close and is running the suite to prove the flake is gone."),
            isModelWritten: true)
        return facts
    }

    public static func board(now: Date) -> AgentBoard {
        let working = entry(
            "w", "Fix reconnect test", profile: studio, machine: "studio", now: now, active: true,
            model: "claude-opus-5", effort: Ultracode.effortLevel)
        let asking = entry(
            "ask", "CI migration", profile: homelab, machine: "homelab", now: now, active: true,
            model: "gpt-5.1-codex", effort: "high")
        let landing = entry(
            "l", "Landing page refresh", profile: homelab, machine: "homelab", now: now, active: true,
            agents: 2, task: "Searching the footer", model: "deepseek-v4-pro")
        let release = entry(
            "r", "Release notes", profile: studio, machine: "studio", now: now,
            work: BackgroundWork(tasks: 1, task: "swift test --parallel", since: now.addingTimeInterval(-1320)),
            model: "kimi-k2", effort: "low")
        let deploy = entry(
            "d", "Deploy check", profile: studio, machine: "studio", now: now, updated: 720,
            model: "gemini-3-pro")
        let bash = call("b", "Bash", ["command": .string("rm -rf build && swift build -c release")], .pending)
        let ask = PermissionRequest(id: "perm", sessionID: "ask", title: "Bash", toolName: "Bash")
        let asked = AgentFacts.read(
            state: ConversationState(
                messages: [user("migrate the CI", now: now, ago: 300), turn([bash], now: now, ago: 130)],
                status: .running, pendingPermissions: [ask], hasLoadedTranscript: true),
            agents: [], seen: ["perm": now.addingTimeInterval(-120)], now: now)
        let done = AgentFinish(
            id: studio + "/d", profileID: studio, sessionID: "d", title: "Deploy check",
            machine: "studio", outcome: .done,
            line: AgentFinish.line(outcome: .done, duration: 372, tools: 14, files: 3),
            endedAt: now.addingTimeInterval(-720), unread: true)
        return AgentBoard.read(
            sources: [
                AgentSource(entry: working, facts: facts(now: now), reachable: true, unread: false),
                AgentSource(entry: asking, facts: asked, reachable: true, unread: false),
                AgentSource(entry: landing, facts: nil, reachable: true, unread: false),
                AgentSource(entry: release, facts: nil, reachable: true, unread: false),
                AgentSource(entry: deploy, facts: nil, reachable: true, unread: true),
            ], finished: [done], now: now)
    }

    public static func hour(now: Date) -> AgentHour {
        var log = AgentHourLog()
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func note(
            _ id: String, _ title: String, _ machine: String, _ phase: AgentHourPhase?, _ minutes: Double,
            parent: String? = nil
        ) {
            let profile = machine == "homelab" ? homelab : studio
            let session = id.split(separator: "#").first.map(String.init) ?? id
            log.note(
                id: profile + "/" + id, parentID: parent.map { profile + "/" + $0 },
                profileID: profile, sessionID: session, title: title, machine: machine, phase: phase,
                at: at(minutes))
        }
        log.beginObserving(at: at(52))
        note("w", "Fix reconnect test", "studio", .working, 52)
        note("w", "Fix reconnect test", "studio", nil, 38)
        log.end(id: studio + "/w", outcome: .done, at: at(38))
        note("w", "Fix reconnect test", "studio", .working, 21)
        note("w#x", "Explore", "studio", .working, 11, parent: "w")
        note("w#x", "Explore", "studio", nil, 3, parent: "w")
        note("w#b", "swift test", "studio", .background, 4, parent: "w")
        note("ask", "CI migration", "homelab", .working, 35)
        note("ask", "CI migration", "homelab", .needsYou, 12)
        note("l", "Landing page refresh", "homelab", .working, 18)
        note("f", "Auth flow", "studio", .working, 28)
        note("f", "Auth flow", "studio", nil, 16)
        log.end(id: studio + "/f", outcome: .failed, at: at(16))
        note("d", "Deploy check", "studio", .working, 16)
        note("d", "Deploy check", "studio", nil, 10)
        log.end(id: studio + "/d", outcome: .done, at: at(10))
        note("r", "Release notes", "studio", .background, 32)
        return log.hour(now: now)
    }
}
