import CodingAgentKit
import Foundation
import Testing

@testable import Tailscode

/// A time stands where the person came back after a while and where a day begins, and nowhere else.
@MainActor
struct TranscriptDatingTests {
    private let noon = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_798_000_000))
        .addingTimeInterval(12 * 3600)

    private func at(_ minutes: Double) -> Date { noon.addingTimeInterval(minutes * 60) }

    private func dated(_ messages: [(id: String, role: MessageRole, minutes: Double)]) -> [String] {
        let said = messages.map {
            ChatMessage(
                id: $0.id, role: $0.role, agentType: .claudeCode,
                parts: [MessagePart(id: "x", kind: .text("Words of \($0.id)."))], createdAt: at($0.minutes))
        }
        return ChatRowBuilder.makeRows(from: said, agents: ChatViewController.SubagentPlacement()).compactMap { row in
            if case .timestamp = row.content { return row.messageID }
            return nil
        }
    }

    @Test func onlyThePersonComingBackIsDated() {
        #expect(
            dated([
                ("first", .user, 0), ("reply", .assistant, 40), ("soon", .user, 44), ("work", .assistant, 90),
                ("back", .user, 96),
            ]) == ["back"])
    }

    @Test func theFirstMessageOfADayIsDatedWhoeverWroteIt() {
        #expect(
            dated([
                ("first", .user, 0), ("night", .assistant, 13 * 60), ("later", .assistant, 14 * 60),
                ("skipped", .assistant, 4 * 24 * 60),
            ]) == ["night", "skipped"])
    }

    @Test func aMessageBeingSentWearsTheDateItsRowWillWear() {
        #expect(!TranscriptDating().dates(.user, at: at(0)))
        #expect(!TranscriptDating(after: at(0)).dates(.user, at: at(4)))
        #expect(TranscriptDating(after: at(0)).dates(.user, at: at(6)))
        #expect(TranscriptDating(after: at(12 * 60 - 1)).dates(.user, at: at(12 * 60)))
    }
}
