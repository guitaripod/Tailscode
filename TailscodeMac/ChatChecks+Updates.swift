import AppKit
import CodingAgentKit
import TailscodeCore

extension ChatChecks {
    /// Lines background work reports back with read as the newest one, whose last word opens the
    /// ones before it, and take no line of their own to say so.
    static func foldingUpdates(_ expect: (Bool, String) throws -> Void) throws {
        let chat = "selftest-updates"
        CleanChatLevels.set(.briefing, for: chat)
        defer { CleanChatLevels.set(nil, for: chat) }
        func words(_ id: String, _ role: MessageRole, _ text: String) -> ChatMessage {
            message(id, role, [MessagePart(id: "x", kind: .text(text))])
        }
        let messages = [
            words("uq", .user, "Rebuild the sync."), words("ur", .assistant, "The builder runs."),
            words("up1", .assistant, "The builder is at three of nine."),
            words("up2", .assistant, "The builder is at nine of nine."),
        ]
        let builder = TranscriptRowBuilder()
        builder.cleanChat = chat
        func read() -> (prose: [String], mark: URL?) {
            var prose: [String] = []
            var mark: URL?
            for row in builder.rows(for: messages) {
                guard case .agentProse(let text, let rendered) = row.kind else { continue }
                prose.append(text)
                mark = TranscriptRow.cleanMark(in: rendered)?.address
            }
            return (prose, mark)
        }
        let folded = read()
        try expect(
            folded.prose == ["The builder runs.", "The builder is at nine of nine."],
            "a run of updates reads as its newest line and nothing else: \(folded.prose)")
        try expect(folded.mark.map(CleanMark.press) == true, "the newest update ends on the mark that opens the rest")
        builder.cleanMoved()
        let opened = read()
        try expect(opened.prose.count == 3, "a press shows every update: \(opened.prose)")
        _ = opened.mark.map(CleanMark.press)
        builder.cleanMoved()
        try expect(read().prose == folded.prose, "and a second press folds them again")
        let choices = folded.mark.map { CleanMark.choices($0, surface: .regular).map(\.act) } ?? []
        try expect(choices == [.toggle, .shorter, .fuller], "the mark's menu moves the chat a stop: \(choices)")
    }
}
