import CodingAgentKit
import Foundation

/// An answer while it is written: the message as it stands, and what each piece the model hands
/// over changes in it.
struct DeviceChatAnswer: Sendable {
    /// What a lookup is called on the message. Every surface words a call by its name, so it is one
    /// they know as a search, and never the title of a chat: a chat about an edit read as one.
    static let lookup = "Search"

    var message: ChatMessage
    let began: Date
    var task: Task<Void, Never>?

    init(message: ChatMessage, began: Date) {
        self.message = message
        self.began = began
    }

    /// Takes a piece and says what a reader has to be told of it. The model hands over its whole
    /// answer each time and mostly adds to the end, which is told as the words added; when it
    /// rewords what it had already said the paragraph is told again.
    mutating func take(_ piece: DeviceChatPiece, now: Date) -> [BackendEvent] {
        switch piece {
        case .answer(let words):
            return write(words, now: now)
        case .toolStarted(let id, let seeks):
            let call = ToolCall(
                id: id, name: Self.lookup, status: .running, input: .object(["query": .string(seeks)]), launchedAt: now)
            return put(MessagePart(id: id, kind: .tool(call), startedAt: now))
        case .toolEnded(let id, let output):
            guard let index = message.parts.firstIndex(where: { $0.id == id }),
                case .tool(var call) = message.parts[index].kind
            else { return [] }
            call.status = .completed
            call.output = output
            return put(MessagePart(id: id, kind: .tool(call), startedAt: message.parts[index].startedAt))
        case .usage(let read, let written):
            let usage = MessageUsage(input: read, output: written)
            message.usage = usage
            message.totalTokens = usage.total
            return []
        }
    }

    private mutating func write(_ words: String, now: Date) -> [BackendEvent] {
        guard let last = message.parts.last, case .text(let before) = last.kind else {
            guard !words.isEmpty else { return [] }
            let id = "text-\(message.parts.count)"
            return put(MessagePart(id: id, kind: .text(words), startedAt: now))
        }
        guard words != before else { return [] }
        guard words.hasPrefix(before) else {
            return put(MessagePart(id: last.id, kind: .text(words), startedAt: last.startedAt))
        }
        let added = String(words.dropFirst(before.count))
        message.parts[message.parts.count - 1].appendText(added)
        return [.partTextDelta(messageID: message.id, partID: last.id, delta: added)]
    }

    private mutating func put(_ part: MessagePart) -> [BackendEvent] {
        if let index = message.parts.firstIndex(where: { $0.id == part.id }) {
            message.parts[index] = part
        } else {
            message.parts.append(part)
        }
        return [.partUpserted(messageID: message.id, part)]
    }

    mutating func close(at now: Date, stopped: Bool, failure: DeviceChatFailure?) {
        message.isStreaming = false
        message.completedAt = now
        message.duration = now.timeIntervalSince(began)
        if stopped { message.finishReason = DeviceChatRecord.stopped }
        if let failure { message.error = DeviceChatWords.said(of: failure) }
        message.parts = message.parts.map { part in
            guard case .tool(var call) = part.kind, call.status == .running else { return part }
            call.status = .stopped
            return MessagePart(id: part.id, kind: .tool(call), startedAt: part.startedAt)
        }
    }
}
