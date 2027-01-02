import CodingAgentKit
import Foundation

/// What an agent said between the pictures of a staged turn, read from the `turn.json` beside them, so that the words
/// fit what is seen. `PictureWorkDemo` stages it; a folder without one gets the words that were written for its checks.
public struct PictureWorkScript: Decodable, Sendable {
    public struct Step: Decodable, Sendable {
        public let says: String
        /// What the command that drew its pictures was for.
        public let does: String
        public let pictures: [String]
    }

    /// The turn as a model told it: the shape a device's model answers in.
    public struct Told: Codable, Sendable {
        public let title: String
        public let now: String
        public let stages: [String]
    }

    public let asked: String
    public let steps: [Step]
    /// What the agent says last, once the turn is over.
    public let ended: String
    /// What the agent is at while the turn still runs.
    public let goesOn: String
    public let told: Told?

    public static func read(in folder: String) -> PictureWorkScript? {
        FileManager.default.contents(atPath: folder + "/turn.json")
            .flatMap { try? JSONDecoder().decode(PictureWorkScript.self, from: $0) }
    }

    /// The turn as a transcript. `isOpen` leaves it running, with no last word.
    public func conversation(
        in source: String, isOpen: Bool, now: Date = Date()
    ) -> (messages: [ChatMessage], staged: [PictureWorkDemo.Staged]) {
        var staged: [PictureWorkDemo.Staged] = []
        var parts: [MessagePart] = []
        for (round, step) in steps.enumerated() {
            parts.append(MessagePart(id: "w\(round)", kind: .text(step.says)))
            for picture in step.pictures {
                let id = "draw-\(staged.count)"
                let path = PictureWorkDemo.logical(picture)
                let made = ServerFile.reference(path: path, mime: "image/png", revision: id)
                staged.append(.init(source: "\(source)/\(picture)", file: made))
                let input: [String: JSONValue] = [
                    "command": .string("blender -b robot.blend -P render.py -- \(path)"), "description": .string(step.does),
                ]
                let call = ToolCall(id: id, name: "Bash", status: .completed, input: .object(input), made: [made])
                parts.append(MessagePart(id: id, kind: .tool(call)))
            }
        }
        if !isOpen, let last = steps.last?.pictures.last {
            let path = PictureWorkDemo.logical(last)
            parts.append(MessagePart(id: "done", kind: .text("\(ended)\n\n\(path)")))
            staged.append(
                .init(
                    source: "\(source)/\(last)",
                    file: ServerFile.reference(path: path, mime: "image/png", revision: PictureWorkDemo.answer)))
        }
        func message(_ id: String, _ role: MessageRole, _ parts: [MessagePart], ago: TimeInterval = 0) -> ChatMessage {
            ChatMessage(id: id, role: role, agentType: .claudeCode, parts: parts, createdAt: now.addingTimeInterval(-ago))
        }
        var messages = [
            message(PictureWorkDemo.prompt, .user, [MessagePart(id: "t", kind: .text(asked))], ago: 1_800),
            message(PictureWorkDemo.answer, .assistant, parts),
        ]
        if isOpen {
            messages.append(message("demo-pictures-now", .assistant, [MessagePart(id: "t", kind: .text(goesOn))]))
        }
        return (messages, staged)
    }
}
