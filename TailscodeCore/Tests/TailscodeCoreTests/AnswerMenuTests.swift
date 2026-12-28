import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct AnswerMenuTests {
    private let answer = ChatMessage(
        id: "a", role: .assistant, agentType: .claudeCode,
        parts: [MessagePart(id: "t", kind: .text("First **part**."))], createdAt: Date())

    private func titles(_ menu: AnswerMenu) -> [[String]] { menu.sections.map { $0.map(\.title) } }

    @Test func plainWordsOfferTheWholeAnswer() {
        let menu = AnswerMenu.make(for: answer, block: .words("First **part**."), branch: true)
        #expect(
            titles(menu) == [
                ["Copy Answer", "Copy as Plain Text", "Quote in Reply"], ["Try with another model…"],
            ])
        #expect(menu.sections[0][2].act == .quote("> First **part**.\n\n"))
    }

    @Test func whatWasClickedComesFirst() {
        let link = URL(string: "https://x.dev/a?b=1&c=2")!
        let menu = AnswerMenu.make(
            for: answer, block: .words("First **part**."), selection: "First\npart", link: link, branch: false)
        #expect(
            titles(menu) == [
                ["Copy Selection", "Quote in Reply"], ["Open Link", "Copy Link"],
                ["Copy Answer", "Copy as Plain Text"],
            ])
        #expect(menu.sections[0].map(\.act) == [.copyWords("First\npart"), .quote("> First\n> part\n\n")])
        #expect(menu.sections[1].map(\.act) == [.openLink(link), .copyLink(link)])
    }

    @Test func aBlockOffersItself() {
        let code = AnswerMenu.make(for: answer, block: .code("a\n  b"), branch: false)
        #expect(code.sections.first?.first?.title == "Copy Code")
        #expect(code.sections.first?.first?.act == .copyWords("a\n  b"))
        let table = MarkdownTable(header: ["A", "B"], alignments: [.leading, .leading], rows: [["1", "**2**"]])
        let menu = AnswerMenu.make(for: answer, block: .table(table), branch: false)
        #expect(menu.sections.first?.first?.act == .copyWords("A\tB\n1\t2"))
    }

    @Test func anEmptySelectionIsNone() {
        let menu = AnswerMenu.make(for: answer, block: nil, selection: " \n", branch: false)
        #expect(titles(menu) == [["Copy Answer", "Copy as Plain Text"]])
    }

    @Test func anAnswerWithNoWordsYetOffersNoCopy() {
        let empty = ChatMessage(id: "e", role: .assistant, agentType: .claudeCode, parts: [], createdAt: Date())
        #expect(AnswerMenu.make(for: empty, block: nil, branch: false).sections.isEmpty)
    }

    @Test func theHeadingSaysWhenAndWho() {
        let now = Date()
        let menu = AnswerMenu.make(for: answer, block: nil, branch: false, modelName: "Opus", now: now)
        #expect(menu.heading == "\(MessageHover.stamp(answer.createdAt, now: now)) · Opus")
        #expect(!AnswerMenu.make(for: answer, block: nil, branch: false, now: now).heading.contains("·"))
    }
}
