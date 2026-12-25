import CodingAgentKit
import Foundation

/// A device chat as it is kept: what a list says of it, what was said in it and where the part the
/// model still reads begins.
struct DeviceChatRecord: Codable, Sendable, Equatable {
    var session: AgentSession
    var messages: [ChatMessage]
    /// The first message the model was last given; nil while it reads the whole conversation.
    var readsFrom: String?
    /// Whether the person named the conversation, which no model may then rename.
    var isNamed: Bool?

    static let stopped = "aborted"

    mutating func closeOpenTurn(at now: Date? = nil) {
        session.isActive = false
        session.turnOpen = false
        for index in messages.indices where messages[index].isStreaming {
            messages[index].isStreaming = false
            messages[index].completedAt = now ?? messages[index].createdAt
            messages[index].finishReason = Self.stopped
            messages[index].parts = messages[index].parts.map { part in
                guard case .tool(var call) = part.kind, call.status == .running else { return part }
                call.status = .stopped
                return MessagePart(id: part.id, kind: .tool(call), startedAt: part.startedAt)
            }
        }
    }

    mutating func replace(_ message: ChatMessage) {
        guard let index = messages.lastIndex(where: { $0.id == message.id }) else { return }
        messages[index] = message
    }

    /// Moves the line that says where the model's reading begins to stand above `message`.
    mutating func draws(from message: String?) {
        readsFrom = message
        messages.removeAll { $0.id == DeviceChat.seamID }
        guard let index = messages.firstIndex(where: { $0.id == message }) else { return }
        let at = messages[index].createdAt
        messages.insert(
            ChatMessage(
                id: DeviceChat.seamID, role: .system, agentType: .claudeCode,
                parts: [MessagePart(id: "note", kind: .note(TranscriptNote(.remark(DeviceChatWords.forgets))))],
                createdAt: at, completedAt: at),
            at: index)
    }

    /// The words the person wrote, without what the app folded in after them.
    static func words(_ text: String) -> String {
        PasteFold.glance(CarryMark.split(text)?.rest ?? text)
    }

    /// A name for a conversation until a better one is found: the first line of what it began with.
    static func name(from text: String) -> String? {
        let line = words(text).split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces)
        guard let line, !line.isEmpty else { return nil }
        guard line.count > 60 else { return line }
        let cut = line.prefix(60)
        return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
    }

    /// The end of an answer as a list quotes it.
    static func last(of message: ChatMessage) -> String? {
        let line = message.text.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces)
        guard let line, !line.isEmpty else { return message.error }
        return line.count > 200 ? line.prefix(200) + "…" : line
    }

    func hit(for query: String) -> TranscriptSearchHit? {
        var found: [TranscriptMatch] = []
        var total = 0
        for message in messages {
            let text = message.text
            guard let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            total += 1
            guard found.count < 5 else { continue }
            let from = text.index(range.lowerBound, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex
            let to = text.index(range.upperBound, offsetBy: 120, limitedBy: text.endIndex) ?? text.endIndex
            found.append(
                TranscriptMatch(kind: "text", role: message.role, text: String(text[from..<to]), at: message.createdAt))
        }
        guard total > 0 else { return nil }
        return TranscriptSearchHit(
            sessionID: session.id, title: session.title, updatedAt: session.updatedAt, matches: found, total: total)
    }
}
