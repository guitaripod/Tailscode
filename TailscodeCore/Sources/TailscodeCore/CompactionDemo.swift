import CodingAgentKit
import Foundation

/// One question that kept an agent at work for hours, compacting on the way: the turn that used to
/// fill the chapters panel with a row for each. For every client's staged views and selftests, so
/// the three are looked at over the same conversation.
public enum CompactionDemo {
    public static let compactions = 10

    public static func seamID(_ number: Int) -> String { "compact-demo-c\(number)" }

    /// - Parameter answered: whether the turn has ended with its answer, or is still at work right
    ///   after its last compaction.
    public static func conversation(answered: Bool = true, now: Date = Date()) -> [ChatMessage] {
        let start = now.addingTimeInterval(-Double(compactions + 1) * stretch)
        var messages = [
            message("u", .user, [.text("Move every store in the app onto the new sync engine, and keep the tests green.")], at: start)
        ]
        for number in 1...compactions {
            let ended = start.addingTimeInterval(Double(number) * stretch)
            messages.append(message("w\(number)", .assistant, work(number), at: ended))
            messages.append(message("c\(number)", .system, [.compaction(trade(number))], at: ended))
        }
        guard answered else { return messages }
        let end: [MessagePart.Kind] = [
            .text("All eleven stores sync through the new engine now, and the 412 tests pass."),
        ]
        messages.append(message("a", .assistant, work(compactions + 1) + end, at: now))
        return messages
    }

    private static let stretch: TimeInterval = 22 * 60

    private static func trade(_ number: Int) -> Compaction {
        Compaction(
            trigger: .auto, tokensBefore: 366_000 + number * 1_370, tokensAfter: 22_000 + number * 910,
            duration: 58 + Double(number * 3), preservedMessageCount: 4,
            summary: number == compactions
                ? "Ten of the eleven stores are moved. The last is `DraftStore`, whose tests are next." : nil)
    }

    private static func work(_ number: Int) -> [MessagePart.Kind] {
        let store = "Sources/Stores/Store\(number).swift"
        return [
            .text("Store \(number) next."),
            call("read-\(number)", "Read", ["file_path": .string(store)]),
            call(
                "edit-\(number)", "Edit",
                [
                    "file_path": .string(store), "old_string": .string("legacy.save(item)"),
                    "new_string": .string("engine.commit(item)"),
                ]),
            call("test-\(number)", "Bash", ["command": .string("swift test --filter Store\(number)Tests")]),
        ]
    }

    private static func call(_ id: String, _ name: String, _ input: [String: JSONValue]) -> MessagePart.Kind {
        .tool(ToolCall(id: "compact-demo-\(id)", name: name, status: .completed, input: .object(input), output: "ok"))
    }

    private static func message(
        _ id: String, _ role: MessageRole, _ kinds: [MessagePart.Kind], at date: Date
    ) -> ChatMessage {
        ChatMessage(
            id: "compact-demo-\(id)", role: role, agentType: .claudeCode,
            parts: kinds.enumerated().map { MessagePart(id: "p\($0.offset)", kind: $0.element) },
            createdAt: date, completedAt: date)
    }
}
