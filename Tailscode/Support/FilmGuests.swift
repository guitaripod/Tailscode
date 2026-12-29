import AgentTestSupport
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore

#if DEBUG
    /// A chat on a model of one's own that Opus is called into: the two talk it out in front of whoever asked, and Opus
    /// answers once more when it is asked again (docs/guests.md). Unlike a `FilmTalk` it has more than one voice, so the
    /// scene says each of them on its own clock and the machine behind it only waits.
    @MainActor
    final class FilmGuests {
        /// Who speaks: the chat's own model, or the one that was called.
        enum Voice { case own, guest }

        /// Something done before it speaks.
        struct Step {
            let tool: String
            let input: [String: JSONValue]
            let title: String
            let output: String
        }

        static let ask = "The app freezes when I open a photo. Why?"
        static let call = "@opus is that right?"
        static let again = "was Gemma any good?"

        private static let folder = "/Users/demo/dev/albums"
        private static let own = "ollama/gemma4:27b"
        private static let guest = ChatSpeaker(
            handle: "opus", name: "Opus", model: "claude-opus-5", level: "high", machine: "studio", server: DemoWorld.claudeProfile.id,
            run: "opus#1")
        private static let host = ChatSpeaker(
            handle: "gemma-4", name: "Gemma 4", model: own, machine: "studio", server: DemoWorld.claudeProfile.id, local: true)

        let session = AgentSession(
            id: "film-guests", agentType: .claudeCode, title: "Photos freeze the app", directory: folder, createdAt: Date(), updatedAt: Date(),
            model: "omp/" + own, reasoningEffort: "medium")

        let backend: MockBackend
        private var said = 0

        init() {
            backend = MockBackend(
                agentType: .claudeCode, scripts: [session.id: Self.past], replyTurns: [[MockScriptStep(.status(.running), delay: .seconds(86_400))]],
                interactive: true, sessions: [session], models: Self.models,
                capabilities: BackendCapabilities(
                    supportsFileBrowsing: true, supportsDiffs: false, supportsPermissions: true, supportsMultipleSessions: true,
                    supportsModelSelection: true, supportsAttachments: true, supportsReasoningEffort: true, supportsAbort: true,
                    supportsPeers: true, supportsGuests: true))
        }

        private static let models =
            [ModelInfo(id: own, name: "Gemma 4", providerID: "omp", contextWindow: 131_072, agentName: "Oh My Pi")]
            + [("claude-opus-5", "Opus"), ("claude-sonnet-5", "Sonnet"), ("claude-haiku-4-5", "Haiku")].map { id, name in
                ModelInfo(id: id, name: name, providerID: "anthropic", variants: ["low", "medium", "high"], contextWindow: 1_000_000)
            }

        /// What was asked first, and what the chat's own model made of it.
        private static var past: [MockScriptStep] {
            [
                asked("asked", ask, at: Date().addingTimeInterval(-60), of: nil),
                message("first", .own, streaming: false, parts: [
                    MessagePart(id: "words", kind: .text("Your photos are too big. Make them all smaller and it will stop."))
                ]),
            ].map { MockScriptStep(.messageUpserted($0, replaceParts: true), delay: .zero) } + [MockScriptStep(.status(.idle), delay: .zero)]
        }

        /// The message that calls Opus in, as it lands in the chat.
        func callIn() {
            backend.say(.messageUpserted(Self.asked("called", Self.call, at: Date(), of: [Self.guest]), replaceParts: true), in: session.id)
            backend.say(.status(.running), in: session.id)
        }

        /// One turn as it streams: what is done first, then the words at a pace that can be read along.
        func say(_ voice: Voice, _ words: String, after step: Step? = nil) async {
            said += 1
            let id = "said-\(said)"
            await pause(0.25)
            backend.say(.messageUpserted(Self.message(id, voice, streaming: true, parts: []), replaceParts: true), in: session.id)
            backend.say(.status(.running), in: session.id)
            await pause(0.3)
            if let step {
                put(step, .running, in: id)
                await pause(0.75)
                put(step, .completed, in: id)
                await pause(0.15)
            }
            backend.say(.partUpserted(messageID: id, MessagePart(id: "words", kind: .text(""))), in: session.id)
            for word in words.split(separator: " ", omittingEmptySubsequences: false) {
                backend.say(.partTextDelta(messageID: id, partID: "words", delta: "\(word) "), in: session.id)
                await pause(0.065)
            }
            backend.say(.messageUpserted(Self.message(id, voice, streaming: false, parts: []), replaceParts: false), in: session.id)
        }

        /// The word goes from `voice` to the other one.
        func handOver(from voice: Voice) {
            let speaker = voice == .own ? Self.host : Self.guest
            var note = ChatMessage(
                id: "over-\(said)", role: .system, agentType: .claudeCode,
                parts: [
                    MessagePart(
                        id: "over-\(said)/note",
                        kind: .note(TranscriptNote(.workFinished("\(speaker.name) answered", work: .agent, outcome: .completed))))
                ], createdAt: Date(), completedAt: Date())
            note.speaker = speaker
            backend.say(.messageUpserted(note, replaceParts: true), in: session.id)
        }

        func rest() { backend.say(.status(.idle), in: session.id) }

        private func put(_ step: Step, _ status: ToolStatus, in id: String) {
            let call = ToolCall(
                id: "\(id)-tool", name: step.tool, status: status, input: .object(step.input), output: status == .completed ? step.output : nil,
                title: step.title)
            backend.say(.partUpserted(messageID: id, MessagePart(id: "step", kind: .tool(call))), in: session.id)
        }

        private func pause(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(MidgarFilmPace.stretched(seconds)))
        }

        private static func asked(_ id: String, _ words: String, at date: Date, of guests: [ChatSpeaker]?) -> ChatMessage {
            ChatMessage(
                id: id, role: .user, agentType: .claudeCode, parts: [MessagePart(id: "words", kind: .text(words))], createdAt: date,
                addressed: guests)
        }

        private static func message(_ id: String, _ voice: Voice, streaming: Bool, parts: [MessagePart]) -> ChatMessage {
            var message = ChatMessage(
                id: id, role: .assistant, agentType: .claudeCode, parts: parts, createdAt: Date(), completedAt: streaming ? nil : Date(),
                isStreaming: streaming, providerID: voice == .own ? "omp" : "anthropic", modelID: voice == .own ? own : guest.model)
            message.speaker = voice == .own ? nil : guest
            return message
        }
    }

    extension FilmGuests.Step {
        static let read = FilmGuests.Step(
            tool: "Read", input: ["file_path": .string("Sources/Albums/PhotoView.swift")], title: "Read PhotoView.swift",
            output: "let photo = UIImage(contentsOfFile: path)")
        static let measure = FilmGuests.Step(
            tool: "Bash", input: ["command": .string("albums open small.jpg"), "description": .string("Open a small photo")],
            title: "Open a small photo", output: "froze for 0.4 s")
        static let fix = FilmGuests.Step(
            tool: "Edit",
            input: [
                "file_path": .string("Sources/Albums/PhotoView.swift"),
                "old_string": .string("let photo = UIImage(contentsOfFile: path)"),
                "new_string": .string("let photo = await loader.photo(at: path)"),
            ], title: "Edit PhotoView.swift", output: "Applied 1 edit")
        static let test = FilmGuests.Step(
            tool: "Bash", input: ["command": .string("swift test"), "description": .string("Run the tests")], title: "Run the tests",
            output: "All tests passed")
    }
#endif
