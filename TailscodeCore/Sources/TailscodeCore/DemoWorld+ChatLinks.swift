import AgentTestSupport
import CodingAgentKit
import Foundation

/// `TAILSCODE_DEMO_LINKS=1` adds a chat that reads and asks two others, one on its own machine and
/// one on another, and the chat it asked, with the question standing in it: the demo every client
/// checks its linked chats against (docs/chat-links.md). Unset, the demo world holds exactly what it
/// always did.
extension DemoWorld {
    public static let linksDemoEnabled = ProcessInfo.processInfo.environment["TAILSCODE_DEMO_LINKS"] != nil

    public static let linkAskingID = "demo-link-store"
    public static let linkAskedID = "demo-link-film"
    static let linkFirstCall = "l1ask1"
    static let linkSecondCall = "l1ask2"
    private static let askingTitle = "Write the store page for 2.3"
    private static let askedTitle = "Film the launch clip"
    private static let notesTitle = "Write the v2.3 release notes"
    private static let question = "Which three stills from the clip show the new composer best? I need them in 16:9, with their paths."
    private static let answer =
        "The three that show it best are at 0:04, 0:11 and 0:19: the box opening, a picture landing in it, and the send. They are in `out/stills/`, already cut to 16:9."

    static var linkSessions: [AgentSession] {
        guard linksDemoEnabled else { return [] }
        return [
            AgentSession(
                id: linkAskingID, agentType: .claudeCode, title: askingTitle,
                directory: "/Users/demo/dev/pulse-site", createdAt: ago(900), updatedAt: ago(15),
                isActive: true, model: "claude-opus-4-8", reasoningEffort: "high"),
            AgentSession(
                id: linkAskedID, agentType: .claudeCode, title: askedTitle,
                directory: "/Users/demo/dev/pulse-film", createdAt: ago(9_000), updatedAt: ago(610),
                model: "claude-sonnet-5", reasoningEffort: "medium", lastWords: answer),
        ]
    }

    static var linkScripts: [String: [MockScriptStep]] {
        guard linksDemoEnabled else { return [:] }
        return [linkAskingID: askingScript, linkAskedID: askedScript]
    }

    static var linkRuns: [String: [SubagentSummary]] {
        guard linksDemoEnabled else { return [:] }
        let runs = [
            PeerRun(
                run: "film-the-launch-clip#1", handle: "film-the-launch-clip", name: askedTitle, role: .ask,
                model: "claude-sonnet-5", machine: "studio", server: "demo-claude", sessionID: linkAskedID, state: .done,
                headline: answer.replacingOccurrences(of: "`", with: ""), startedAt: ago(680), settledAt: ago(610),
                chat: PeerChatRef(sessionID: linkAskedID, title: askedTitle), question: question),
            PeerRun(
                run: "write-the-v2.3-release#1", handle: "write-the-v2.3-release", name: notesTitle, role: .ask,
                model: "ollama/glm-4.7-air:latest", machine: "homelab", server: "demo-opencode", local: true,
                sessionID: "demo-o4", state: .working, step: "Reading CHANGELOG.md", startedAt: ago(40),
                chat: PeerChatRef(sessionID: "demo-o4", title: notesTitle),
                question: "What are the three changes a person notices first in 2.3, in the order you would say them?"),
        ]
        return [
            linkAskingID: runs.map { run in
                SubagentSummary(
                    id: "peer:" + run.run, title: run.name, agentType: "peer", updatedAt: run.settledAt ?? now,
                    isActive: !run.state.isSettled, isCompleted: run.state == .done, startedAt: run.startedAt,
                    currentTool: run.step, peer: run)
            }
        ]
    }

    private static var askingScript: [MockScriptStep] {
        [
            step(user("l1u1", .claudeCode, """
                Write the store page for 2.3. Use the stills from @film-the-launch-clip and say what @write-the-v2.3-release says, only shorter.

                <peers lead="Opus 4.8" machine="studio">
                @film-the-launch-clip: the chat "\(askedTitle)" on studio, run by Sonnet, folder /Users/demo/dev/pulse-film, session \(linkAskedID)
                @write-the-v2.3-release: the chat "\(notesTitle)" on homelab, run by GLM 4.7 Air, folder /home/demo/dev/acme-api, session demo-o4
                A chat named here is another conversation the person has.
                </peers>
                """, at: ago(720))),
            step(assistant("l1a1", .claudeCode, at: ago(700), model: "claude-opus-4-8", parts: [
                MessagePart(id: "r1", kind: .tool(ToolCall(
                    id: "l1read1", name: "mcp__tailscode__chat_read", status: .completed,
                    input: .object(["chat": .string("@film-the-launch-clip")]),
                    output: "The chat \"\(askedTitle)\" on studio, run by Sonnet.\n\nPerson: Cut the launch clip to thirty seconds."))),
                MessagePart(id: "t1", kind: .text(
                    "The clip's chat says the stills exist, but not which ones show the composer, so I asked it.")),
                MessagePart(id: "k1", kind: .tool(ToolCall(
                    id: linkFirstCall, name: "mcp__tailscode__chat_ask", status: .completed,
                    input: .object(["chat": .string("@film-the-launch-clip"), "message": .string(question)]),
                    output: "film-the-launch-clip#1: \"\(askedTitle)\" has your question."))),
            ])),
            step(assistant("l1a2", .claudeCode, at: ago(60), streaming: true, model: "claude-opus-4-8", parts: [
                MessagePart(id: "t2", kind: .text(
                    "All three stills are in and cut to 16:9. The words are left: I'm asking the chat that wrote the release notes what matters most.")),
                MessagePart(id: "k2", kind: .tool(ToolCall(
                    id: linkSecondCall, name: "mcp__tailscode__chat_ask", status: .running,
                    input: .object(["chat": .string("@write-the-v2.3-release")])))),
            ])),
        ]
    }

    private static var askedScript: [MockScriptStep] {
        [
            step(user("l2u1", .claudeCode, "Cut the launch clip to thirty seconds and keep the part where the composer opens.", at: ago(9_000))),
            step(assistant("l2a1", .claudeCode, at: ago(8_600), model: "claude-sonnet-5", parts: [
                MessagePart(id: "t", kind: .text(
                    "It runs thirty seconds now and opens on the composer. I also saved a still from every cut to `out/stills/`."))
            ])),
            step(user("l2u2", .claudeCode, """
                <peer-task lead="claude-opus-4-8" chat="\(askingTitle)" machine="studio" role="ask" run="film-the-launch-clip#1" kind="chat" session="\(linkAskingID)">
                Another conversation of the person you work with asks you this.
                </peer-task>

                \(question)
                """, at: ago(680))),
            step(assistant("l2a2", .claudeCode, at: ago(610), model: "claude-sonnet-5", parts: [
                MessagePart(id: "t", kind: .text(answer))
            ])),
        ]
    }
}
