import AgentTestSupport
import CodingAgentKit
import Foundation

/// `TAILSCODE_DEMO_GUESTS=1` adds a chat a local model runs with Opus brought into it: the two
/// answer the person and each other, and Opus is at work as it opens (docs/guests.md). Unset, the
/// demo world holds exactly what it always did.
extension DemoWorld {
    public static let guestsDemoEnabled = ProcessInfo.processInfo.environment["TAILSCODE_DEMO_GUESTS"] != nil

    public static let guestsSessionID = "demo-guests"
    static let guestsTitle = "Why does the upscaler stall?"
    private static let guestsModel = "llama-swap/optimus-crime"

    /// The local model that chat runs on, as Oh My Pi lists it.
    static var guestsModels: [ModelInfo] {
        guard guestsDemoEnabled else { return [] }
        return [ModelInfo(id: guestsModel, name: "Optimus Crime", providerID: "omp", contextWindow: 131_072, agentName: "Oh My Pi")]
    }

    /// Opus as it speaks in that chat, from the chat's own machine.
    public static let guestOpus = ChatSpeaker(
        handle: "opus-4.8", name: "Opus 4.8", model: "claude-opus-4-8", level: "high", machine: "studio", server: "demo-claude",
        run: "opus-4.8#1")

    static var guestsSessions: [AgentSession] {
        guard guestsDemoEnabled else { return [] }
        return [
            AgentSession(
                id: guestsSessionID, agentType: .claudeCode, title: guestsTitle,
                directory: "/Users/demo/dev/pulse-film", createdAt: ago(600), updatedAt: ago(8), isActive: true,
                model: "omp/" + guestsModel, reasoningEffort: "medium")
        ]
    }

    static var guestsScripts: [String: [MockScriptStep]] {
        guard guestsDemoEnabled else { return [:] }
        return [guestsSessionID: guestsScript]
    }

    private static func by(_ guest: ChatSpeaker, _ message: ChatMessage) -> ChatMessage {
        var message = message
        message.speaker = guest
        return message
    }

    private static func to(_ guest: ChatSpeaker, _ message: ChatMessage) -> ChatMessage {
        var message = message
        message.addressed = [guest]
        return message
    }

    private static func handover(_ id: String, from speaker: ChatSpeaker, at date: Date) -> ChatMessage {
        by(speaker, note(id, .workFinished("\(speaker.name) answered", work: .agent, outcome: .completed), at: date))
    }

    private static func own(_ id: String, at date: Date, parts: [MessagePart]) -> ChatMessage {
        assistant(id, .claudeCode, at: date, model: guestsModel, provider: "omp", parts: parts)
    }

    private static func ran(_ id: String, _ name: String, _ input: [String: JSONValue], _ output: String) -> MessagePart {
        MessagePart(
            id: id, kind: .tool(ToolCall(id: "g-" + id, name: name, status: .completed, input: .object(input), output: output)))
    }

    private static var guestsScript: [MockScriptStep] {
        let lead = ChatSpeaker(
            handle: "optimus-crime", name: "Optimus Crime", model: guestsModel, machine: "studio", server: "demo-claude",
            local: true)
        return [
            step(user("g1u1", .claudeCode, "The upscaler hangs at the end of every clip. Find out why.", at: ago(560))),
            step(own("g1a1", at: ago(540), parts: [
                ran("r1", "Bash", ["command": .string("nvidia-smi")], "GPU 0: 97 % · 81 GB / 96 GB"),
                MessagePart(id: "t", kind: .text(
                    "The card is nearly full when it stops, so I think it runs out of memory on the last batch. Lowering the batch size to 2 should fix it.")),
            ])),
            step(to(guestOpus, user("g1u2", .claudeCode, "@opus-4.8 do you buy that?", at: ago(400)))),
            step(by(guestOpus, assistant("g1a2", .claudeCode, at: ago(380), model: "claude-opus-4-8", parts: [
                ran("r2", "Read", ["file_path": .string("/Users/demo/dev/pulse-film/upscale.py")], "def flush(self): …"),
                MessagePart(id: "t", kind: .text(
                    "Not quite. The memory is high through the whole clip, not only at the end. `flush()` waits for four frames, and the last batch only has as many as are left, so it waits forever.\n\n@optimus-crime did it ever finish on a clip whose frame count divides by four?")),
            ]))),
            step(handover("g1n1", from: guestOpus, at: ago(330))),
            step(own("g1a3", at: ago(320), parts: [
                ran("r3", "Bash", ["command": .string("grep -c done logs/*.log")], "clip-240.log:1\nclip-241.log:0"),
                MessagePart(id: "t", kind: .text(
                    "Yes. The 240-frame clip finished and the 241-frame one did not. I was wrong about the memory.\n\n@opus-4.8 will you fix `flush()`, or shall I?")),
            ])),
            step(handover("g1n2", from: lead, at: ago(280))),
            step(by(guestOpus, assistant(
                "g1a4", .claudeCode, at: ago(20), streaming: true, model: "claude-opus-4-8", parts: [
                    MessagePart(id: "t", kind: .text(
                        "I have it open, so I'll do it: the last batch goes out with whatever is left in it.")),
                    MessagePart(id: "e", kind: .tool(ToolCall(
                        id: "g-edit", name: "Edit", status: .running,
                        input: .object([
                            "file_path": .string("/Users/demo/dev/pulse-film/upscale.py"),
                            "old_string": .string("if len(batch) == 4:"), "new_string": .string("if len(batch) == 4 or done:"),
                        ])))),
                ]))),
        ]
    }

    static var guestsRuns: [String: [SubagentSummary]] {
        guard guestsDemoEnabled else { return [:] }
        let run = PeerRun(
            run: "opus-4.8#1", handle: "opus-4.8", name: guestOpus.name, role: .work, model: guestOpus.model, level: "high",
            machine: "studio", server: "demo-claude", state: .working, startedAt: ago(400), speaks: true)
        return [
            guestsSessionID: [
                SubagentSummary(
                    id: "peer:opus-4.8#1", title: run.name, agentType: "peer", updatedAt: ago(8), isActive: true,
                    isCompleted: false, startedAt: run.startedAt, peer: run)
            ]
        ]
    }
}
