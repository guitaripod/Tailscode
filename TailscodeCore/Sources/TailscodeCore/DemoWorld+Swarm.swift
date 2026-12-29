import AgentTestSupport
import CodingAgentKit
import Foundation

/// `TAILSCODE_DEMO_SWARM=1` adds a lead that runs peers on three machines, with a run in every
/// state a card draws: the demo every client checks its peer cards against (docs/model-swarm.md
/// §7). Unset, the demo world holds exactly what it always did.
extension DemoWorld {
    public static let swarmDemoEnabled = ProcessInfo.processInfo.environment["TAILSCODE_DEMO_SWARM"] != nil

    public static let swarmSessionID = "demo-swarm"
    static let swarmTitle = "Speed up the level loader"
    static let swarmLead = "Opus 4.8"
    static let swarmFirstCall = "c7start1"
    static let swarmSecondCall = "c7start2"

    static var swarmSessions: [AgentSession] {
        guard swarmDemoEnabled else { return [] }
        return [
            AgentSession(
                id: swarmSessionID, agentType: .claudeCode, title: swarmTitle,
                directory: "/Users/demo/dev/pulse-server", createdAt: ago(1_500), updatedAt: ago(20),
                isActive: true, model: "claude-opus-4-8", reasoningEffort: "high"),
            AgentSession(
                id: "demo-swarm-astra", agentType: .claudeCode, title: "Profile the level loader",
                directory: "/Users/demo/dev/pulse-server", createdAt: ago(1_150), updatedAt: ago(700),
                model: "claude-sonnet-5", reasoningEffort: "medium",
                lastWords: "Parsing the tile table twice was most of it: the loader is 3.1× faster now.",
                askedBy: PeerAskedBy(
                    machine: "studio", sessionID: swarmSessionID, title: swarmTitle, model: swarmLead, run: "astra#1")),
            AgentSession(
                id: swarmPastID, agentType: .claudeCode, title: swarmPastTitle,
                directory: "/Users/demo/dev/pulse-server", createdAt: ago(3_000), updatedAt: ago(60),
                model: "claude-sonnet-5", reasoningEffort: "medium", lastWords: "The flag is gone and the last word is back."),
            AgentSession(
                id: swarmRestingID, agentType: .claudeCode, title: swarmRestingTitle,
                directory: "/Users/demo/dev/pulse-server", createdAt: ago(9_000), updatedAt: ago(8_400),
                model: "claude-opus-4-8", reasoningEffort: "high",
                lastWords: "Two peers are on it. I pick this up when they report."),
            swarmPeer("neon#1", "Check the tile cache change", began: 690, active: true, model: "neon"),
            swarmPeer("flint#1", "What breaks in the save format", began: 300, settled: 280, model: "flint-v1.1-free"),
            swarmPeer("haiku#1", "Summarise the save format", began: 5, active: true, model: "claude-haiku-4-5"),
            swarmPeer(
                "haiku#1", "Who else reads the buffer", under: swarmPastID, began: 1_880, settled: 1_850,
                model: "claude-haiku-4-5"),
            swarmPeer(
                "fable#1", "Write the save format migration", under: swarmRestingID, began: 8_500, active: true,
                model: "claude-fable-5"),
        ]
    }

    /// The peers' chats the second machine holds.
    static var swarmHomelabSessions: [AgentSession] {
        guard swarmDemoEnabled else { return [] }
        return [
            swarmPeer("qwen-1#1", "Add a tile cache keyed by content hash", began: 1_190, active: true, model: "qwen3.6-coder"),
            swarmPeer("qwen-2#1", "Try a memory-mapped tile table", began: 1_190, active: true, model: "qwen3.6-coder"),
            swarmPeer("deepseek#1", "Read the save format's history", began: 300, settled: 240, model: "deepseek-v4"),
            swarmPeer(
                "opus#1", "Find what drops the last word", under: swarmPastID, began: 2_885, settled: 2_757,
                model: "claude-opus-4-8"),
            swarmPeer(
                "opus#2", "Is the model at fault?", under: swarmPastID, began: 2_885, settled: 2_794,
                model: "claude-opus-4-8"),
            swarmPeer(
                "qwen-1#1", "Convert the old fixtures", under: swarmRestingID, began: 8_500, active: true,
                model: "qwen3.6-coder"),
        ]
    }

    private static func swarmPeer(
        _ run: String, _ title: String, under lead: String = swarmSessionID, began: TimeInterval,
        settled: TimeInterval? = nil, active: Bool = false, model: String
    ) -> AgentSession {
        let leadTitles = [swarmPastID: swarmPastTitle, swarmRestingID: swarmRestingTitle]
        return AgentSession(
            id: swarmPeerID(run, under: lead), agentType: .claudeCode, title: title,
            directory: "/Users/demo/dev/pulse-server", createdAt: ago(began), updatedAt: ago(settled ?? 10),
            isActive: active, model: model,
            askedBy: PeerAskedBy(
                machine: "studio", sessionID: lead, title: leadTitles[lead] ?? swarmTitle, model: swarmLead, run: run))
    }

    /// The chat a run is held in, by its lead: `demo-swarm-qwen-1-1`.
    private static func swarmPeerID(_ run: String, under lead: String = swarmSessionID) -> String {
        lead + "-" + run.replacingOccurrences(of: "#", with: "-")
    }

    /// A lead at rest whose peers still work: what lifts a chat on Home that would sit in Recents.
    static let swarmRestingID = "demo-swarm-resting"
    static let swarmRestingTitle = "Move the save files to the new format"
    static let swarmPastTitle = "Dictation drops the last word"

    static var swarmRestingRuns: [SubagentSummary] {
        summaries([
            PeerRun(
                run: "fable#1", handle: "fable", name: "Fable", role: .work, model: "claude-fable-5", machine: "studio",
                server: "demo-claude", sessionID: swarmPeerID("fable#1", under: swarmRestingID), state: .working,
                startedAt: ago(8_500)),
            PeerRun(
                run: "qwen-1#1", handle: "qwen-1", name: "Qwen 1", role: .work, model: "omp/llama-swap/qwen3.6-coder",
                machine: "homelab", server: "demo-opencode", local: true, sessionID: swarmPeerID("qwen-1#1", under: swarmRestingID),
                state: .working, startedAt: ago(8_500)),
        ])
    }

    static var swarmDemoRuns: [String: [SubagentSummary]] {
        guard swarmDemoEnabled else { return [:] }
        return [swarmSessionID: swarmRuns, swarmPastID: swarmPastRuns, swarmRestingID: swarmRestingRuns]
    }

    static var swarmScripts: [String: [MockScriptStep]] {
        guard swarmDemoEnabled else { return [:] }
        return [
            swarmSessionID: swarmLeadScript,
            swarmPastID: swarmPastScript,
            "demo-swarm-astra": [
                step(user("c7p1", .claudeCode, swarmPeerTask, at: ago(1_150))),
                step(assistant("c7p2", .claudeCode, at: ago(700), model: "claude-sonnet-5", parts: [
                    MessagePart(id: "t", kind: .text(
                        "Parsing the tile table twice was most of it: the loader is 3.1× faster now. I kept one parse and handed the table to both passes; `LevelLoaderTests` pass."))
                ])),
            ],
        ]
    }

    private static var swarmPeerTask: String {
        """
        <peer-task lead="\(swarmLead)" chat="\(swarmTitle)" machine="studio" role="work" run="astra#1">
        You are working for another model, \(swarmLead), which leads the chat "\(swarmTitle)" on studio and hands you this task.
        </peer-task>

        Profile `LevelLoader.load` on the big fixture and make it faster without changing what it returns.
        """
    }

    private static var swarmLeadScript: [MockScriptStep] {
        [
            step(user("c7u1", .claudeCode, """
                Have @astra profile the level loader while @qwen tries a tile cache, and @neon checks both. Then see what @pi-flash, @flint, @deepseek and @haiku make of the save format.

                <peers lead="\(swarmLead)" machine="studio">
                @astra: GPT-6.3 Astra via Codex on homelab, role work
                @qwen-1: Qwen 3.6 Coder via Oh My Pi on homelab, local, costs nothing, role work
                @qwen-2: Qwen 3.6 Coder via Oh My Pi on homelab, local, costs nothing, role work
                @neon: Neon via opencode on studio, role check
                @pi-flash: Pi Flash via Oh My Pi on arch, local, costs nothing, role ask
                @flint: Flint via opencode on studio, role ask
                @deepseek: DeepSeek V4 via Oh My Pi on homelab, role ask
                @haiku: Haiku 4.5 on studio, role ask
                You lead. Hand each peer a self-contained task with the tailscode peer tools.
                </peers>
                """, at: ago(1_200))),
            step(assistant("c7a1", .claudeCode, at: ago(1_190), model: "claude-opus-4-8", parts: [
                MessagePart(id: "r", kind: .reasoning(
                    "Profiling and the cache don't depend on each other, so both start now; Neon checks every change before I apply it.")),
                MessagePart(id: "s1", kind: .tool(ToolCall(
                    id: swarmFirstCall, name: "mcp__tailscode__peer_start", status: .completed,
                    input: .object(["runs": .array([
                        .object(["peer": .string("astra"), "task": .string("Profile LevelLoader.load and make it faster.")]),
                        .object(["peer": .string("qwen-1"), "task": .string("Add a tile cache keyed by content hash.")]),
                        .object(["peer": .string("qwen-2"), "task": .string("Try a memory-mapped tile table.")]),
                    ])]),
                    output: "astra#1 started on homelab (work).\nqwen-1#1 started on homelab (work).\nqwen-2#1 started on homelab (work).\nneon#1 checks every change.",
                    title: "Start 3 peers"))),
                MessagePart(id: "w1", kind: .tool(ToolCall(
                    id: "c7wait1", name: "mcp__tailscode__peer_wait", status: .completed,
                    input: .object(["run": .string("astra#1")]), output: "astra#1 done.", title: "Wait for astra#1"))),
                MessagePart(id: "a1", kind: .tool(ToolCall(
                    id: "c7apply1", name: "mcp__tailscode__peer_apply", status: .completed,
                    input: .object(["run": .string("astra#1")]), output: "Applied 4 files.", title: "Apply astra#1"))),
                MessagePart(id: "t1", kind: .text(
                    "Astra's change is in: one parse of the tile table instead of two, 3.1× faster on the big fixture, and Neon passed it. Qwen is still on the cache.")),
            ])),
            step(assistant("c7a2", .claudeCode, at: ago(300), streaming: true, model: "claude-opus-4-8", parts: [
                MessagePart(id: "s2", kind: .tool(ToolCall(
                    id: swarmSecondCall, name: "mcp__tailscode__peer_start", status: .running,
                    input: .object(["runs": .array([
                        .object(["peer": .string("pi-flash"), "task": .string("Read the save format and list what breaks on a version bump.")]),
                        .object(["peer": .string("flint"), "task": .string("Same question, second opinion.")]),
                        .object(["peer": .string("deepseek"), "task": .string("Same question, third opinion.")]),
                        .object(["peer": .string("haiku"), "task": .string("Summarise the save format in ten lines.")]),
                    ])]),
                    title: "Start 4 peers"))),
            ])),
        ]
    }

    /// A chat whose runs are long over, with two messages of the person's since: what a run leaves
    /// behind once the talk has moved on. Two were begun by a tool of another name, as an agent that
    /// reaches its tools through one of its own begins them, and no call names the third.
    public static let swarmPastID = "demo-swarm-past"

    private static var swarmPastScript: [MockScriptStep] {
        func said(_ id: String, _ seconds: TimeInterval, _ words: String) -> MockScriptStep {
            step(assistant(id, .claudeCode, at: ago(seconds), model: "claude-sonnet-5", parts: [
                MessagePart(id: "t", kind: .text(words))
            ]))
        }
        return [
            step(user("c8u1", .claudeCode, "Dictation drops the last word since yesterday. Have two of Opus look into it.", at: ago(2_900))),
            step(assistant("c8a1", .claudeCode, at: ago(2_890), model: "claude-sonnet-5", parts: [
                MessagePart(id: "s", kind: .tool(ToolCall(
                    id: "c8start", name: "Bash", status: .completed,
                    input: .object(["command": .string("Starting diagnosis peer runs")]),
                    output: "opus#1 started on homelab (work).\nopus#2 started on homelab (work).\nResults come back by themselves."))),
                MessagePart(id: "t", kind: .text(
                    "Both point at the same flag: `-vsync` was passed twice, so the last buffer never left the recorder.")),
            ])),
            step(user("c8u2", .claudeCode, "Is anything else reading that buffer?", at: ago(1_900))),
            said("c8a2", 1_890, "Only the level meter, and it copies what it needs before the recorder lets go."),
            step(user("c8u3", .claudeCode, "Then take the flag out.", at: ago(900))),
            said("c8a3", 890, "The flag is gone and the last word is back. The recorder's tests pass."),
        ]
    }

    static var swarmPastRuns: [SubagentSummary] {
        func opus(_ run: String, _ seconds: TimeInterval, _ headline: String) -> PeerRun {
            PeerRun(
                run: run, handle: "opus", name: "Opus", role: .work, model: "claude-opus-4-8", machine: "homelab",
                server: "demo-opencode", sessionID: swarmPeerID(run, under: swarmPastID), state: .done,
                headline: headline, spendUSD: 0.32, startedAt: ago(2_885), settledAt: ago(2_885 - seconds))
        }
        let haiku = PeerRun(
            run: "haiku#1", handle: "haiku", name: "Haiku", role: .ask, model: "claude-haiku-4-5", machine: "studio",
            server: "demo-claude", sessionID: swarmPeerID("haiku#1", under: swarmPastID), state: .done,
            headline: "The level meter is the only other reader.", spendUSD: 0.01, startedAt: ago(1_880), settledAt: ago(1_850))
        return summaries([
            opus("opus#1", 128, "The recorder is what drops it: `-vsync` is passed twice and the last buffer is never flushed."),
            opus("opus#2", 91, "The words are whole until the recorder, so the model is not at fault."), haiku,
        ])
    }

    static var swarmRuns: [SubagentSummary] {
        let lead = ago(1_190)
        let later = ago(300)
        let files = PeerPatch(files: [
            PeerPatchFile(path: "Sources/Pulse/Levels/LevelLoader.swift", added: 148, removed: 12),
            PeerPatchFile(path: "Sources/Pulse/Levels/TileTable.swift", added: 41, removed: 4),
            PeerPatchFile(path: "Tests/PulseTests/LevelLoaderTests.swift", added: 19, removed: 2),
            PeerPatchFile(path: "Sources/Pulse/Levels/Profiling.swift", added: 4, removed: 0),
        ])
        let runs: [PeerRun] = [
            PeerRun(
                run: "astra#1", handle: "astra", name: "Astra", role: .work, model: "codex/gpt-6.3-astra", level: "high",
                machine: "homelab", server: "demo-opencode", sessionID: "demo-swarm-astra", state: .done,
                headline: "Parsing the tile table twice was most of it: the loader is 3.1× faster now.", files: files,
                applied: PeerApplied(applied: files.files.map(\.path)),
                checks: [PeerCheck(handle: "neon", run: "neon#1", verdict: .pass)], spendUSD: 0.41,
                startedAt: lead, settledAt: ago(700)),
            PeerRun(
                run: "qwen-1#1", handle: "qwen-1", name: "Qwen 1", role: .work, model: "omp/llama-swap/qwen3.6-coder",
                machine: "homelab", server: "demo-opencode", local: true, sessionID: swarmPeerID("qwen-1#1"),
                state: .working, step: "Running LevelLoaderTests",
                startedAt: lead),
            PeerRun(
                run: "qwen-2#1", handle: "qwen-2", name: "Qwen 2", role: .work, model: "omp/llama-swap/qwen3.6-coder",
                machine: "homelab", server: "demo-opencode", local: true, sessionID: swarmPeerID("qwen-2#1"),
                state: .waitsForPerson,
                asks: [PeerAsk(id: "c7ask", title: "rm -rf .build/tile-cache && swift test --filter TileTable", tool: "Bash")],
                startedAt: lead),
            PeerRun(
                run: "neon#1", handle: "neon", name: "Neon", role: .check, model: "opencode/opencode/neon", machine: "studio",
                server: "demo-claude", sessionID: swarmPeerID("neon#1"),
                state: .checking, step: "Reading the tile cache change", checking: "qwen-1#1",
                spendUSD: 0.02, startedAt: ago(690)),
            PeerRun(
                run: "pi-flash#1", handle: "pi-flash", name: "Pi Flash", role: .ask, model: "omp/llama-swap/optimus-crime",
                machine: "arch", server: "arch", local: true, state: .waitingForMachine, startedAt: later,
                awaySince: ago(130)),
            PeerRun(
                run: "flint#1", handle: "flint", name: "Flint", role: .ask, model: "opencode/opencode/flint-v1.1-free",
                machine: "studio", server: "demo-claude", sessionID: swarmPeerID("flint#1"), state: .failed,
                failure: "402 Insufficient Balance: top up the provider to go on.", startedAt: later, settledAt: ago(280)),
            PeerRun(
                run: "deepseek#1", handle: "deepseek", name: "DeepSeek", role: .ask, model: "omp/deepseek/v4",
                machine: "homelab", server: "demo-opencode", sessionID: swarmPeerID("deepseek#1"),
                state: .stopped, spendUSD: 0.01, startedAt: later,
                settledAt: ago(240)),
            PeerRun(
                run: "haiku#1", handle: "haiku", name: "Haiku", role: .ask, model: "claude-haiku-4-5", machine: "studio",
                server: "demo-claude", sessionID: swarmPeerID("haiku#1"),
                state: .starting, startedAt: ago(5)),
            PeerRun(
                run: "neon#2", handle: "neon", name: "Neon", role: .check, model: "opencode/opencode/neon", machine: "studio",
                server: "demo-claude", state: .waitingForChange, startedAt: later),
        ]
        return summaries(runs)
    }

    private static func summaries(_ runs: [PeerRun]) -> [SubagentSummary] {
        runs.map { run in
            SubagentSummary(
                id: "peer:" + run.run, title: run.name, agentType: "peer", updatedAt: run.settledAt ?? now,
                isActive: !run.state.isSettled, isCompleted: run.state == .done, startedAt: run.startedAt,
                currentTool: run.step, todosDone: run.run == "qwen-1#1" ? 3 : nil,
                todosTotal: run.run == "qwen-1#1" ? 7 : nil,
                currentTodo: run.run == "qwen-1#1" ? "Key the cache by content hash" : nil, peer: run)
        }
    }
}
