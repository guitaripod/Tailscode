import CodingAgentKit
import Foundation

/// The arena's demo: six fictional sessions from six makers at six efforts, each making a new call
/// every beat, read through the same `AgentBoard.read` and `AgentWall.read` the tower feeds, so the
/// fight it shows is the fight real work makes. One asks the person now and then, one breaks a
/// call, two finish and are followed by a fresh session, one has helpers out.
extension AgentDemo {
    /// Seconds between the demo's beats; a client reads the wall again on each.
    public static let arenaBeat = 1.15

    private struct ArenaPart {
        let id: String
        let title: String
        let model: String
        let effort: String
        let moves: [Int]
        let life: Int
        let ending: AgentFinish.Outcome?
        let asks: Bool
        let flaky: Bool
        let squad: Bool
    }

    private static let arenaCast: [ArenaPart] = [
        ArenaPart(
            id: "fable", title: "Fix reconnect test", model: "claude-fable-5", effort: "max",
            moves: [0, 1, 2, 0, 3, 1, 0, 6], life: 46, ending: .done, asks: false, flaky: false, squad: true),
        ArenaPart(
            id: "codex", title: "Landing page refresh", model: "gpt-5.1-codex", effort: "high",
            moves: [2, 0, 0, 4, 1, 7], life: 0, ending: nil, asks: false, flaky: true, squad: false),
        ArenaPart(
            id: "opus", title: "CI migration", model: "claude-opus-5", effort: "xhigh",
            moves: [1, 2, 1, 0, 5], life: 0, ending: nil, asks: true, flaky: false, squad: false),
        ArenaPart(
            id: "gemini", title: "Docs pass", model: "gemini-3-pro", effort: "high",
            moves: [3, 2, 0, 0, 6], life: 38, ending: .failed, asks: false, flaky: false, squad: false),
        ArenaPart(
            id: "qwen", title: "Index rebuild", model: "qwen3-coder:30b", effort: "think",
            moves: [1, 1, 2, 0], life: 0, ending: nil, asks: false, flaky: true, squad: false),
        ArenaPart(
            id: "deep", title: "Parser rewrite", model: "deepseek-reasoner", effort: "medium",
            moves: [0, 2, 7, 0, 1, 4], life: 0, ending: nil, asks: false, flaky: false, squad: true),
    ]

    /// The arena demo's wall at `beat`, read at `now`.
    public static func arenaWall(now: Date, beat: Int) -> AgentWall {
        AgentWall.read(board: arenaBoard(now: now, beat: beat), hour: nil, now: now, aspect: wallAspect, previous: nil)
    }

    /// The board the arena demo's wall is read from at `beat`, for a client that answers its asks
    /// through the same cards a real board's asks wear.
    public static func arenaBoard(now: Date, beat: Int) -> AgentBoard {
        var sources: [AgentSource] = []
        var finished: [AgentFinish] = []
        for (n, part) in arenaCast.enumerated() {
            let age = max(0, beat + n * 5)
            let generation = part.life > 0 ? age / part.life : 0
            let phase = part.life > 0 ? age % part.life : age
            let id = "\(part.id)-\(generation)"
            if let ending = part.ending, phase >= part.life - 5 {
                var finish = ended(id, part.title, ending, at: now.addingTimeInterval(-Double(phase - part.life + 5) * arenaBeat))
                finish.brief = WallBrief(said: nil, files: [])
                finished.append(finish)
                continue
            }
            let calls = arenaCalls(part, id: id, phase: phase, slot: n)
            let fill = min(0.92, 0.18 + Double(phase % 24) * 0.031)
            let asking = part.asks && (phase / 8) % 3 == 2
            var permissions: [PermissionRequest] = []
            var seen: [String: Date] = [:]
            if asking, let last = calls.last {
                let request = PermissionRequest(id: "perm-" + last.id, sessionID: id, title: "Bash", toolName: "Bash")
                permissions = [request]
                seen[request.id] = now.addingTimeInterval(-Double(phase % 8) * arenaBeat)
            }
            sources.append(source(
                id, part.title,
                state: conversation(part.title.lowercased(), calls, now: now, permissions: permissions, fill: fill),
                agents: part.squad ? arenaHelpers(now: now, phase: phase) : [], seen: seen, effort: part.effort,
                model: part.model, now: now))
        }
        return AgentBoard.read(sources: sources, finished: finished.filter { $0.endedAt <= now }, now: now)
    }

    private static func arenaHelpers(now: Date, phase: Int) -> [SubagentSummary] {
        let count = 1 + (phase / 6) % 3
        return (0..<count).map { n in
            SubagentSummary(
                id: "helper-\(n)", title: ["Explore", "Review", "Test"][n], updatedAt: now, isActive: true,
                startedAt: now.addingTimeInterval(-Double(30 + n * 40)), toolCount: 4 + n * 3, currentTool: "Read",
                todosDone: n, todosTotal: 4, currentTodo: "reading the retry paths")
        }
    }

    private static func arenaCalls(_ part: ArenaPart, id: String, phase: Int, slot: Int) -> [ToolCall] {
        let files = ["Backoff.swift", "Parser.swift", "footer.css", "deploy.yml", "Index.swift", "README.md"]
        let commands = ["swift test", "npm run build", "swift build", "git diff --stat", "make lint", "cargo test"]
        let pages = ["developer.apple.com", "swift.org", "docs.github.com"]
        return (max(0, phase - 2)...phase).map { k in
            let kind = part.moves[(k + slot) % part.moves.count]
            let callID = "\(id)-c\(k)"
            let failing = part.flaky && k % 7 == 6
            let status: ToolStatus = k < phase ? .completed : (failing ? .error : .running)
            let file = "/repo/Sources/" + files[(k + slot) % files.count]
            switch kind {
            case 0:
                let lines = String(repeating: "x\n", count: 3 + (k * 7 + slot) % 40)
                return call(callID, "Edit", ["file_path": .string(file), "old_string": .string("a\nb"), "new_string": .string(lines)], status)
            case 1:
                return call(callID, "Bash", ["command": .string(commands[(k + slot) % commands.count])], status)
            case 2:
                return call(callID, "Read", ["file_path": .string(file)], status)
            case 3:
                return call(callID, "WebFetch", ["url": .string("https://" + pages[k % pages.count] + "/docs")], status)
            case 4:
                return call(callID, "Grep", ["pattern": .string(["retry", "jitter", "TODO"][k % 3])], status)
            case 5:
                return call(callID, "Write", ["file_path": .string(file), "content": .string("one\ntwo\nthree\n")], status)
            case 6:
                return call(callID, "TodoWrite", ["todos": .array([])], status)
            default:
                return call(callID, "Task", ["description": .string("Explore the retry paths"), "subagent_type": .string("Explore")], status)
            }
        }
    }
}
