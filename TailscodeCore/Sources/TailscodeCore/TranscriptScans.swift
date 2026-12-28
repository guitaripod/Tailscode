import CodingAgentKit
import Foundation

/// What was found in each message of a chat, kept by the chat from one rebuild to the next.
///
/// A transcript is laid out again for every word of an answer, and each pass over it (the media its
/// replies name, the pictures nobody is shown, the calls that wear a card, the status lines Clean
/// folds) asked every part of every message its question again to learn about the one that grew: in
/// a chat of six thousand calls, a whole frame of an older iPhone for each word. A finding here
/// stands while its message holds the very parts it was found in.
///
/// One chat holds one and hands it to every pass; a pass given none reads the messages as it finds
/// them, and finds the same.
public final class TranscriptScans {
    var media = MessageScans<MediaMentions.Scan>()
    var handedPictures = MessageScans<[String]>()
    var expansions = MediaMentions.Expansions()
    var pictures = MessageScans<PictureShowing.Scan>()
    var seenPictures = MessageScans<TurnPictures.Scan>()
    var turnPictures = TurnPictures.Decisions()
    var workflows = MessageScans<TurnWorkflowGathering.Scan>()
    var statusLines = MessageScans<Bool>()
    var steps = MessageScans<Bool>()
    private var calls = MessageScans<CardCalls>()
    private var board: (calls: [ToolCall], board: TaskBoard)?

    public init() {}

    /// The calls that a client draws as something other than a step of its message.
    private struct CardCalls {
        var board: [ToolCall] = []
        var spawns: [ToolCall] = []
        var peerStarts: [ToolCall] = []

        init(_ message: ChatMessage) {
            for part in message.parts {
                guard case .tool(let call) = part.kind else { continue }
                if TaskBoard.isBoardCall(call.name) { board.append(call) }
                if call.spawnsSubagent { spawns.append(call) }
                if PeerSeat.starts(call) { peerStarts.append(call) }
            }
        }
    }

    /// Whether two messages' parts are one and the same array, told without reading a part.
    public static func isSame(_ left: [MessagePart], _ right: [MessagePart]) -> Bool {
        isSameStorage(left, right)
    }

    /// The calls that started a subagent, in the order they were made.
    public func spawns(in messages: [ChatMessage]) -> [ToolCall] {
        gather(messages, \.spawns)
    }

    /// The calls that started peer runs (`PeerSeat.starts(_:)`), in the order they were made.
    public func peerStarts(in messages: [ChatMessage]) -> [ToolCall] {
        gather(messages, \.peerStarts)
    }

    /// The plan a conversation's board calls add up to, and the call its card hangs off: the newest
    /// list the agent wrote, so the plan stays where the work is rather than sitting at the top of
    /// a long conversation, or past the window a client renders, nowhere at all. The anchor is only
    /// the place, never the card's identity: a card named after the call it stands on was a delete
    /// and an insert for every revision. Folded again only when one of the calls moved.
    public func board(in messages: [ChatMessage]) -> (board: TaskBoard, anchor: String?) {
        let calls = gather(messages, \.board)
        if let held = board, held.calls == calls { return (held.board, calls.last?.id) }
        let folded = TaskBoard.fold(calls)
        board = (calls, folded)
        return (folded, calls.last?.id)
    }

    private func gather(_ messages: [ChatMessage], _ kind: KeyPath<CardCalls, [ToolCall]>) -> [ToolCall] {
        var found: [ToolCall] = []
        for (index, message) in messages.enumerated() {
            let calls = self.calls.scan(of: message, at: index, CardCalls.init)[keyPath: kind]
            if !calls.isEmpty { found += calls }
        }
        self.calls.trim(to: messages.count)
        return found
    }
}

/// One finding per message, by the message's place in the transcript.
///
/// A finding is of the message's id, role, parts and whether it is still streaming, and of nothing
/// else. The parts it was found in are kept with it, so while they are, no other array can come to
/// stand at their address: the same address is the same parts, and asking costs one comparison
/// however many parts there are. A transcript that moves by a message is found again, once.
struct MessageScans<Finding> {
    private struct Entry {
        let id: String
        let role: MessageRole
        let isStreaming: Bool
        let parts: [MessagePart]
        let finding: Finding

        func holds(_ message: ChatMessage) -> Bool {
            isStreaming == message.isStreaming && role == message.role
                && isSameStorage(parts, message.parts) && id == message.id
        }
    }

    private var entries: [Entry?] = []
    /// How many messages were read, for the tests that say what a word may cost.
    private(set) var reads = 0

    mutating func scan(
        of message: ChatMessage, at index: Int, _ find: (ChatMessage) -> Finding
    ) -> Finding {
        if index < entries.count, let entry = entries[index], entry.holds(message) {
            return entry.finding
        }
        let finding = find(message)
        reads += 1
        while entries.count <= index { entries.append(nil) }
        entries[index] = Entry(
            id: message.id, role: message.role, isStreaming: message.isStreaming,
            parts: message.parts, finding: finding)
        return finding
    }

    /// Lets go of the messages past the transcript's end.
    mutating func trim(to count: Int) {
        if entries.count > count { entries.removeSubrange(count...) }
    }
}
