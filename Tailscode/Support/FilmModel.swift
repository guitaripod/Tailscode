import AgentTestSupport
import CodingAgentKit
import Foundation
import TailscodeCore

#if DEBUG
    /// A teapot an agent made in Blender, and made again with a thicker handle while the first one is
    /// looked at. The models themselves are no part of the app: whoever films puts `marketing/film-model`
    /// in `Documents/film`, the files as tailscode-server's `ModelViews` leaves them.
    @MainActor
    final class FilmModel {
        static let ask = "Model a teapot for the table scene."
        static let change = "Make `Handle_L` thicker."

        private static let folder = "/Users/demo/dev/table"
        private static let path = folder + "/teapot.blend"
        private static let made = "The teapot is ready, with its handle, spout and lid as objects of their own.\n\n`\(path)`"
        private static let remade = "The handle is thicker now, and nothing else moved.\n\n`\(path)`"
        private static let again = "again"

        let session = AgentSession(
            id: "film-model", agentType: .claudeCode, title: "Teapot for the table", directory: folder, createdAt: Date(), updatedAt: Date(),
            model: "claude-opus-5", reasoningEffort: "high")

        let backend: MockBackend

        init() {
            backend = MockBackend(
                agentType: .claudeCode, scripts: [session.id: Self.past], replyTurns: [[MockScriptStep(.status(.running), delay: .seconds(86_400))]],
                interactive: true, sessions: [session],
                capabilities: BackendCapabilities(
                    supportsFileBrowsing: true, supportsDiffs: false, supportsPermissions: true, supportsMultipleSessions: true,
                    supportsModelSelection: true, supportsAttachments: true, supportsReasoningEffort: true, supportsAbort: true),
                modelViews: [Self.path: Self.view("teapot"), "\(Self.path)#\(Self.again)": Self.view("again")])
        }

        private static var past: [MockScriptStep] {
            [words("asked", .user, ask, at: -90), words("made", .assistant, made, at: -60)]
                .map { MockScriptStep(.messageUpserted($0, replaceParts: true), delay: .zero) } + [MockScriptStep(.status(.idle), delay: .zero)]
        }

        /// The agent has done what it was asked: the model it names is the newer one.
        func remake() {
            backend.say(.messageUpserted(Self.words(Self.again, .assistant, Self.remade, at: 0), replaceParts: true), in: session.id)
            backend.say(.status(.idle), in: session.id)
        }

        /// The change is asked for, by whoever holds the box.
        func ask() {
            backend.say(.messageUpserted(Self.words("asked-again", .user, Self.change, at: 0), replaceParts: true), in: session.id)
            backend.say(.status(.running), in: session.id)
        }

        private static func words(_ id: String, _ role: MessageRole, _ words: String, at seconds: Double) -> ChatMessage {
            let date = Date().addingTimeInterval(seconds)
            return ChatMessage(
                id: id, role: role, agentType: .claudeCode, parts: [MessagePart(id: "words", kind: .text(words))], createdAt: date,
                completedAt: date)
        }

        /// What the server says of the teapot on its table: one lamp, a cool room, and the camera of its scene.
        private static func view(_ name: String) -> ModelView {
            let file = URL.documentsDirectory.appending(path: "film/\(name)")
            return ModelView(
                model: .init(url: file.appendingPathExtension("glb"), mime: nil, size: nil),
                still: .init(url: file.appendingPathExtension("jpg"), mime: nil, size: nil), isClear: false,
                camera: ModelView.Camera(
                    from: SIMD3(3.6, 3, 4.4), at: SIMD3(0.012886, 1.007158, 0.015748), up: SIMD3(-0.210147, 0.943328, -0.256847), angle: 30.2192),
                light: ModelView.Light(
                    lamps: [
                        ModelView.Light.Lamp(
                            place: SIMD3(4, 6, 4), light: SIMD3(repeating: 190.985931), width: 3, facing: SIMD3(-0.462133, -0.764842, -0.448831),
                            isShadowing: true)
                    ], room: SIMD3(0.05, 0.07, 0.1)),
                size: SIMD3(4.4, 2.01, 4.4), middle: SIMD3(0, 1.065, 0), parts: 6, triangles: 7288, seconds: 2.458, moment: 0,
                backdrop: SIMD3(0.2196, 0.2824, 0.3412),
                names: [
                    "root/Teapot_Body": "Teapot Body", "root/Teapot_Body/Teapot_Lid": "Teapot Lid",
                    "root/Teapot_Body/Teapot_Lid/Lid_Knob": "Lid Knob", "root/Teapot_Body/Handle_L": "Handle_L",
                    "root/Teapot_Body/Spout": "Spout", "root/Table_Top": "Table Top",
                ])
        }
    }
#endif
