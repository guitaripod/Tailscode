import AgentTestSupport
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore

#if DEBUG
    /// What the filmed chats say in the language being photographed. `TAILSCODE_FILM_WORDS` names a file that holds, for
    /// each English sentence, the same one in that language.
    enum FilmWords {
        private static let words = prop("TAILSCODE_FILM_WORDS").flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]

        /// A picture, a film or a book of words that a scene shows, from the file an environment name points at.
        static func prop(_ name: String) -> Data? {
            ProcessInfo.processInfo.environment[name].flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
        }

        static func said(_ english: String) -> String { words[english] ?? english }

        /// Paragraphs and tables, each sentence of them by itself.
        static func said(_ parts: [String]) -> String { parts.map(said).joined(separator: "\n\n") }

        /// A table of figures: its first row is its head.
        static func table(_ rows: [[String]]) -> String {
            var lines = rows.map { "| " + $0.map(said).joined(separator: " | ") + " |" }
            lines.insert("|" + String(repeating: "---|", count: rows[0].count), at: 1)
            return lines.joined(separator: "\n")
        }
    }

    /// One sentence a person asked an agent, what the agent did about it and what it said.
    struct FilmTalk {
        struct Step {
            let tool: String
            let input: [String: JSONValue]
            let title: String
            let output: String
            var said: String?
            /// Whether it waits for a yes before it runs.
            var asks = false
        }

        let id: String
        let title: String
        let machine: String
        var folder: String
        var agent = AgentType.claudeCode
        /// The model that answers, and what else its machine could run.
        var model = "claude-opus-4-8"
        var models: [ModelInfo] = []
        let ask: String
        /// What it sets out to do, ticked off a line at a time as its steps end.
        var plan: [String] = []
        var steps: [Step] = []
        var reply = ""
        var seconds = 0.0
        /// How long its steps and its words take against those of a model at its usual pace.
        var tempo = 1.0
        /// Whether the answer is there when the chat is opened.
        var isAnswered = false
        /// Whether a scene says the answer, on a clock of its own, and its machine only waits for it.
        var isLed = false
        /// What the machine has under the paths the answer names.
        var files: [String: Data] = [:]
        /// Where the machine keeps the picture that is sent with the words.
        var picture: String?
        var git: GitSnapshot?
        var patches: [String: String] = [:]
        var shell: MockTerminalWorld?

        var session: AgentSession {
            AgentSession(
                id: "film-\(id)", agentType: agent, title: FilmWords.said(title), directory: folder, createdAt: Date(), updatedAt: Date(),
                model: models.isEmpty ? model : "anthropic/claude-opus-5", reasoningEffort: models.isEmpty ? "medium" : nil)
        }

        /// The same talk by an agent that is quick about its steps and waits for a yes before the last of them.
        var asking: FilmTalk {
            var talk = self
            talk.tempo = 0.7
            if !steps.isEmpty { talk.steps[steps.count - 1].asks = true }
            return talk
        }

        var backend: MockBackend {
            MockBackend(
                agentType: agent, scripts: [session.id: past], replyTurns: [isLed ? Self.silence : turn], interactive: true, sessions: [session], models: models,
                capabilities: Self.able, git: git, gitPatches: patches, terminals: shell, serverFiles: files)
        }

        private static let able = BackendCapabilities(
            supportsFileBrowsing: true, supportsDiffs: false, supportsPermissions: true, supportsMultipleSessions: true, supportsModelSelection: true,
            supportsAttachments: true, supportsReasoningEffort: true, supportsAbort: true, supportsTerminals: true)

        /// A talk with nothing left to say opens on what was said.
        private var past: [MockScriptStep] {
            guard seconds == 0 || isAnswered else { return [] }
            let question = ChatMessage(
                id: "asked", role: .user, agentType: agent, parts: [MessagePart(id: "q", kind: .text(ask))], createdAt: Date())
            let said = isAnswered ? turn.map { MockScriptStep($0.event, delay: .zero) } : []
            return [MockScriptStep(.messageUpserted(question, replaceParts: true))] + said + [MockScriptStep(.status(.idle))]
        }

        /// What a chat calls the words that end a turn which a scene says.
        static let answerKey = "film:reply"

        /// What a machine says while a scene says its answer.
        private static let silence = [MockScriptStep(.status(.running), delay: .seconds(86_400))]

        /// The answer as it streams: each step begun and then done, and the words at the pace of a fast model. The turn ends a
        /// breath after its last word, for the card that sums it up would otherwise follow the words so closely that it looks
        /// like a stall.
        var turn: [MockScriptStep] {
            var script = echo + [
                MockScriptStep(.messageUpserted(answer(streaming: true), replaceParts: true), delay: Self.paced(360)),
                MockScriptStep(.status(.running), delay: Self.paced(10)),
            ]
            if !plan.isEmpty { script.append(ticked(0, after: 320)) }
            for (n, step) in steps.enumerated() {
                if let said = step.said { script += words(said, part: "s\(n)") }
                for (status, delay) in [(ToolStatus.running, Int(420 * tempo)), (.completed, step.asks ? 2_300 : Int(760 * tempo))] {
                    script.append(
                        MockScriptStep(
                            .partUpserted(
                                messageID: "film",
                                MessagePart(
                                    id: "t\(n)",
                                    kind: .tool(
                                        ToolCall(
                                            id: "film-t\(n)", name: step.tool, status: status, input: .object(step.input),
                                            output: status == .completed ? step.output : nil, title: step.title)))), delay: Self.paced(delay)))
                    if step.asks, status == .running { script.append(question(step)) }
                }
                if !plan.isEmpty { script.append(ticked(n == steps.count - 1 ? plan.count : n + 1, after: 60)) }
            }
            return script + words(reply, part: "reply") + [
                MockScriptStep(.messageUpserted(answer(streaming: false), replaceParts: false), delay: Self.paced(350)),
                MockScriptStep(.status(.idle), delay: Self.paced(60)),
            ]
        }

        /// The yes that a step waits for.
        private func question(_ step: Step) -> MockScriptStep {
            MockScriptStep(
                .permission(PermissionRequest(id: "film-ask", sessionID: session.id, title: step.title, toolName: step.tool)), delay: Self.paced(120))
        }

        private func answer(streaming: Bool) -> ChatMessage {
            ChatMessage(
                id: "film", role: .assistant, agentType: agent, parts: [], createdAt: Date(), isStreaming: streaming, modelID: model)
        }

        /// The question once more with its picture named by the machine that has it now, as a bridge says it back.
        private var echo: [MockScriptStep] {
            guard let picture else { return [] }
            let parts = [
                MessagePart(id: "t", kind: .text(ask)),
                MessagePart(id: "f0", kind: .file(ServerFile.reference(path: picture, mime: "image/png", revision: "film"))),
            ]
            return [
                MockScriptStep(
                    .messageUpserted(
                        ChatMessage(id: "user", role: .user, agentType: agent, parts: parts, createdAt: Date()), replaceParts: true))
            ]
        }

        /// The plan with its first `done` lines ticked and the next one under way.
        private func ticked(_ done: Int, after milliseconds: Int) -> MockScriptStep {
            let lines = plan.enumerated().map { n, line in
                JSONValue.object([
                    "content": .string(line), "status": .string(n < done ? "completed" : n == done ? "in_progress" : "pending"),
                ])
            }
            return MockScriptStep(
                .partUpserted(
                    messageID: "film",
                    MessagePart(
                        id: "plan",
                        kind: .tool(
                            ToolCall(
                                id: "film-plan", name: "TodoWrite", status: .completed, input: .object(["todos": .array(lines)]),
                                title: "Update todos")))), delay: Self.paced(milliseconds))
        }

        private func words(_ text: String, part: String) -> [MockScriptStep] {
            var script = [
                MockScriptStep(
                    .partUpserted(messageID: "film", MessagePart(id: part, kind: .text(""))), delay: Self.paced(Int(260 * tempo)))
            ]
            for word in text.split(separator: " ", omittingEmptySubsequences: false) {
                script.append(MockScriptStep(.partTextDelta(messageID: "film", partID: part, delta: "\(word) "), delay: Self.paced(Int(14 * tempo))))
            }
            return script
        }

        private static func paced(_ milliseconds: Int) -> Duration { MidgarFilmPace.stretched(.milliseconds(milliseconds)) }
    }
#endif
