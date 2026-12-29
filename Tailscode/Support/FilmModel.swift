import AgentTestSupport
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore

#if DEBUG
    /// Something an agent made in Blender, and made again as it was asked to while the first one is looked at.
    /// None of it is part of the app: whoever films names a folder in `TAILSCODE_FILM_FILES`, or fills
    /// `Documents/film`, with what is said (`story.json`) and with both models as tailscode-server's
    /// `ModelViews` leaves them, `first` and `again`. `marketing/film-model` and `marketing/film-robot` are two.
    @MainActor
    final class FilmModel {
        struct Story: Decodable {
            /// The model's path on the made-up computer, and the part of it that is named.
            let file: String
            let part: String
            let title: String
            let ask: String
            let made: String
            let change: String
            /// What the agent does before it answers, and before it answers again.
            let build: String?
            let step: String
            let remade: String
        }

        private static let folder =
            ProcessInfo.processInfo.environment["TAILSCODE_FILM_FILES"].map { URL(filePath: $0) } ?? URL.documentsDirectory.appending(path: "film")
        private static let again = "again"

        let story: Story
        let session: AgentSession
        let backend: MockBackend

        /// `isMade` says whether it was asked for and made before the chat is opened.
        init?(isMade: Bool = true) {
            guard let story = Self.read(Story.self, "story"), let first = Self.view("first"), let remade = Self.view(Self.again) else { return nil }
            self.story = story
            session = AgentSession(
                id: "film-model", agentType: .claudeCode, title: story.title, directory: (story.file as NSString).deletingLastPathComponent,
                createdAt: Date(), updatedAt: Date(), model: "claude-opus-5", reasoningEffort: "high")
            let past = isMade ? [Self.words("asked", .user, story.ask, at: -90), Self.words("made", .assistant, Self.showing(story.made, story.file), at: -60)] : []
            backend = MockBackend(
                agentType: .claudeCode,
                scripts: [
                    session.id: past.map { MockScriptStep(.messageUpserted($0, replaceParts: true), delay: .zero) }
                        + [MockScriptStep(.status(.idle), delay: .zero)]
                ], replyTurns: [[MockScriptStep(.status(.running), delay: .seconds(86_400))]], interactive: true, sessions: [session],
                capabilities: BackendCapabilities(
                    supportsFileBrowsing: true, supportsDiffs: false, supportsPermissions: true, supportsMultipleSessions: true,
                    supportsModelSelection: true, supportsAttachments: true, supportsReasoningEffort: true, supportsAbort: true),
                modelViews: [story.file: first, "\(story.file)#\(Self.again)": remade])
        }

        /// The agent has done what it was asked: the model it names is the newer one.
        func remake() {
            backend.say(
                .messageUpserted(Self.words(Self.again, .assistant, Self.showing(story.remade, story.file), at: 0), replaceParts: true), in: session.id)
            backend.say(.status(.idle), in: session.id)
        }

        /// The change is asked for, by whoever holds the box.
        func ask() {
            backend.say(.messageUpserted(Self.words("asked-again", .user, story.change, at: 0), replaceParts: true), in: session.id)
            backend.say(.status(.running), in: session.id)
        }

        /// The change was asked for by a hand: the agent is seen at work on it for a moment, and answers.
        func work(for seconds: Double = 1.6) async {
            await work("change", story.step, for: seconds)
            remake()
        }

        /// It was asked for by a hand, and is made while one looks on.
        func make(for seconds: Double) async {
            await work("make", story.build ?? story.step, for: seconds)
            backend.say(
                .messageUpserted(Self.words("made", .assistant, Self.showing(story.made, story.file), at: 0), replaceParts: true), in: session.id)
            backend.say(.status(.idle), in: session.id)
        }

        private func work(_ script: String, _ step: String, for seconds: Double) async {
            await pause(0.5)
            backend.say(.messageUpserted(working(script, step, .running), replaceParts: true), in: session.id)
            await pause(seconds)
            backend.say(.messageUpserted(working(script, step, .completed), replaceParts: true), in: session.id)
            await pause(0.3)
        }

        private func working(_ script: String, _ step: String, _ status: ToolStatus) -> ChatMessage {
            let command = "blender -b \((story.file as NSString).lastPathComponent) -P \(script).py"
            let call = ToolCall(
                id: script, name: "Bash", status: status, input: .object(["command": .string(command), "description": .string(step)]),
                output: status == .completed ? "Saved" : nil, title: step)
            return ChatMessage(
                id: "working-\(script)", role: .assistant, agentType: .claudeCode, parts: [MessagePart(id: "call-\(script)", kind: .tool(call))], createdAt: Date(),
                completedAt: status == .completed ? Date() : nil, isStreaming: status != .completed)
        }

        private func pause(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(MidgarFilmPace.stretched(seconds)))
        }

        private static func showing(_ words: String, _ file: String) -> String { "\(words)\n\n`\(file)`" }

        private static func words(_ id: String, _ role: MessageRole, _ words: String, at seconds: Double) -> ChatMessage {
            let date = Date().addingTimeInterval(seconds)
            return ChatMessage(
                id: id, role: role, agentType: .claudeCode, parts: [MessagePart(id: "words", kind: .text(words))], createdAt: date,
                completedAt: date)
        }

        private static func read<Kind: Decodable>(_ kind: Kind.Type, _ name: String) -> Kind? {
            do {
                return try JSONDecoder().decode(kind, from: Data(contentsOf: folder.appending(path: "\(name).json")))
            } catch {
                MidgarLog.error("film: no \(name) to show: \(error)", category: .ui)
                return nil
            }
        }

        private static func view(_ name: String) -> ModelView? {
            guard let facts = read(Facts.self, name) else { return nil }
            let file = folder.appending(path: name)
            return ModelView(
                model: .init(url: file.appendingPathExtension("glb"), mime: nil, size: nil),
                still: .init(url: file.appendingPathExtension("jpg"), mime: nil, size: nil), isClear: false, camera: facts.camera,
                light: facts.light.light, size: facts.size, middle: facts.middle, parts: facts.parts, triangles: facts.triangles,
                seconds: facts.seconds, moment: facts.moment, backdrop: facts.backdrop, names: facts.names)
        }

        /// What the server wrote down of a model (`info.json`).
        private struct Facts: Decodable {
            struct Light: Decodable {
                struct Lamp: Decodable {
                    let at: SIMD3<Double>
                    let light: SIMD3<Double>
                    let width: Double
                    let facing: SIMD3<Double>?
                    let cone: SIMD2<Double>?
                    let shadow: Bool?
                }

                let lamps: [Lamp]
                let room: SIMD3<Double>
                let film: ModelView.Light.Film
                let exposure: Double

                var light: ModelView.Light {
                    ModelView.Light(
                        lamps: lamps.map {
                            .init(place: $0.at, light: $0.light, width: $0.width, facing: $0.facing, cone: $0.cone, isShadowing: $0.shadow ?? false)
                        }, room: room, film: film, exposure: exposure)
                }
            }

            let camera: ModelView.Camera
            let light: Light
            let size: SIMD3<Double>
            let middle: SIMD3<Double>
            let parts: Int
            let triangles: Int
            let seconds: Double?
            let moment: Double?
            let backdrop: SIMD3<Double>?
            let names: [String: String]
        }
    }
#endif
