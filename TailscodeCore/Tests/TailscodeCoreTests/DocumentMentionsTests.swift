import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct DocumentMentionsTests {
    private func answer(_ parts: [MessagePart]) -> ChatMessage {
        ChatMessage(id: "a1", role: .assistant, agentType: .claudeCode, parts: parts, createdAt: Date(timeIntervalSince1970: 0))
    }

    private func words(_ text: String, id: String = "t") -> MessagePart { MessagePart(id: id, kind: .text(text)) }

    private func write(_ path: String, name: String = "Write") -> MessagePart {
        MessagePart(
            id: "c" + path,
            kind: .tool(ToolCall(id: "c" + path, name: name, status: .completed, input: .object(["file_path": .string(path)]))))
    }

    private func documents(_ parts: [MessagePart], asked: Bool = true) -> [String] {
        MediaMentions.expanded([answer(parts)], documents: asked)[0].parts.compactMap {
            guard case .file(let file) = $0.kind, MediaKind.of(file) == .document else { return nil }
            return file.path
        }
    }

    @Test func aDocumentNamedByItsWholePathIsShown() {
        #expect(documents([words("The plan is at `/a/docs/plan.md` and /a/site/index.html.")]) == ["/a/docs/plan.md", "/a/site/index.html"])
    }

    @Test func aClientWithoutAReaderKeepsTheWords() {
        let said = words("/a/docs/plan.md")
        #expect(MediaMentions.expanded([answer([said])])[0].parts == [said])
    }

    @Test func aShortNameIsTheFileTheTurnWrote() {
        #expect(documents([write("/a/docs/plan.md"), words("I wrote docs/plan.md.")]) == ["/a/docs/plan.md"])
        #expect(documents([write("/a/docs/plan.md", name: "Edit"), words("See **plan.md**")]) == ["/a/docs/plan.md"])
        #expect(documents([words("I read docs/plan.md.")]).isEmpty)
        #expect(documents([write("/a/docs/plan.md", name: "Read"), words("I read plan.md.")]).isEmpty)
        #expect(documents([write("/a/docs/myplan.md"), words("See plan.md")]).isEmpty)
        #expect(documents([write("/a/docs/plan.md"), words("Done.")]).isEmpty)
    }

    @Test func oneDocumentIsShownOnceAfterTheLastWordsThatNameIt() {
        let parts = MediaMentions.expanded(
            [answer([words("Writing /a/plan.md", id: "x"), write("/a/plan.md"), words("plan.md is done", id: "y")])], documents: true)[0].parts
        #expect(parts.count == 4)
        #expect(parts.last?.id == "y#media0")
    }

    @Test func aLineThatIsOnlyThePathBecomesTheCard() {
        let parts = MediaMentions.expanded([answer([words("Here:\n\n/a/plan.md")])], documents: true)[0].parts
        #expect(parts.first?.kind == .text("Here:"))
    }
}
