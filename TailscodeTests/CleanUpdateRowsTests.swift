import CodingAgentKit
import Foundation
import TailscodeCore
import Testing

@testable import Tailscode

/// Background work reports back a line at a time. The chat shows the newest line alone, whose last
/// word opens the ones before it; where Ironwit draws the turn he holds those, under one prompt.
@MainActor
struct CleanUpdateRowsTests {
    private let chat = "clean-update-rows"

    private func message(_ id: String, _ role: MessageRole, _ parts: [MessagePart], at second: Double) -> ChatMessage {
        ChatMessage(
            id: id, role: role, agentType: .claudeCode, parts: parts,
            createdAt: Date(timeIntervalSince1970: 1_798_000_000 + second),
            completedAt: Date(timeIntervalSince1970: 1_798_000_000 + second + 1))
    }

    private func words(_ text: String) -> MessagePart { MessagePart(id: "x", kind: .text(text)) }

    private func call(_ id: String) -> MessagePart {
        MessagePart(id: id, kind: .tool(ToolCall(id: id, name: "Bash", status: .completed)))
    }

    private func note(
        _ id: String, _ outcome: TranscriptNote.Outcome = .completed, at second: Double
    ) -> ChatMessage {
        message(
            id, .system,
            [
                MessagePart(
                    id: "note", kind: .note(TranscriptNote(.workFinished("Builder", work: .agent, outcome: outcome))))
            ], at: second)
    }

    private func conversation(glancing: Bool = false) -> [ChatMessage] {
        [
            message("q", .user, [words("Rebuild the sync.")], at: 0),
            message("reply", .assistant, [call("c1"), call("c2"), words("The builder runs in the background.")], at: 10),
            note("n1", at: 20),
            message("p1", .assistant, [words("The builder is at three of nine.")], at: 21),
            note("n2", at: 30),
            message("p2", .assistant, (glancing ? [call("c3")] : []) + [words("The builder is at nine of nine.")], at: 31),
        ]
    }

    private func rows(_ messages: [ChatMessage], brains: Bool) -> [ChatRow] {
        let layout =
            brains
            ? BrainStore().prepare(messages: messages, running: false, awaiting: .none) { _ in NeuralBrainContext() }
            : .none
        return ChatRowBuilder.makeRows(
            from: messages, agents: ChatViewController.SubagentPlacement(), brains: layout,
            clean: CleanContext(chat: chat, surface: .small, isOn: true, staysHere: false))
    }

    private func prose(_ rows: [ChatRow]) -> [String] {
        rows.compactMap { row in
            guard row.role == .assistant, case .text(let text) = row.content else { return nil }
            return text
        }
    }

    @Test(arguments: [false, true])
    func oneIronwitHoldsTheWorkOfAPromptHoweverOftenItReportsBack(glancing: Bool) {
        CleanChatLevels.set(.briefing, for: chat)
        defer { CleanChatLevels.set(nil, for: chat) }
        let drawn = rows(conversation(glancing: glancing), brains: true)
        let brains = drawn.filter { row in
            if case .brain = row.content { return true }
            return false
        }
        #expect(brains.count == 1)
        #expect(prose(drawn) == ["The builder runs in the background.", "The builder is at nine of nine."])
    }

    @Test(arguments: [false, true])
    func theNewestLineStandsAloneAndItsMarkOpensTheRest(glancing: Bool) throws {
        CleanChatLevels.set(.briefing, for: chat)
        defer { CleanChatLevels.set(nil, for: chat) }
        let messages = conversation(glancing: glancing)
        let folded = rows(messages, brains: false)
        #expect(prose(folded) == ["The builder runs in the background.", "The builder is at nine of nine."])
        let mark = try #require(folded.last { $0.messageID == "p2" && $0.clean != nil }?.clean)
        #expect(mark.folded == 1 && !mark.unfolded)

        mark.toggle()
        defer { mark.toggle() }
        let opened = rows(messages, brains: false)
        #expect(
            prose(opened) == [
                "The builder runs in the background.", "The builder is at three of nine.", "The builder is at nine of nine.",
            ])
        #expect(opened.last { $0.messageID == "p2" && $0.clean != nil }?.clean?.unfolded == true)
    }

    @Test(arguments: [true, false])
    func workThatFailedIsAlwaysSaid(brains: Bool) {
        CleanChatLevels.set(.briefing, for: chat)
        defer { CleanChatLevels.set(nil, for: chat) }
        var messages = conversation()
        messages[4] = note("n2", .failed, at: 30)
        let notes = rows(messages, brains: brains).filter { row in
            if case .note = row.content { return true }
            return false
        }
        #expect(notes.map(\.messageID) == ["n2"])
    }

    @Test func aReplyOfCodeAloneCarriesItsMarkUnderItWithNoWords() throws {
        CleanChatLevels.set(.telegram, for: chat)
        defer { CleanChatLevels.set(nil, for: chat) }
        let filler = Array(repeating: "Let me know if you want anything else.", count: 8).joined(separator: " ")
        let reply = message("code", .assistant, [words("```swift\nlet retries = 3\n```\n\n\(filler)")], at: 5)
        let drawn = rows([message("q", .user, [words("Show me.")], at: 0), reply], brains: false)
            .filter { $0.messageID == "code" }
        #expect(prose(drawn).filter { !$0.isEmpty }.isEmpty)
        let mark = try #require(drawn.last)
        #expect(mark.clean != nil && mark.streamedText == nil)
        #expect(drawn.count == 2)
    }
}
