import Testing

@testable import TailscodeCore

@Suite("A prompt box is one line until its words need more")
struct PromptShapeTests {
    @Test("Words that fit beside the buttons leave the box one line, and a break or a row opens it")
    func opens() {
        #expect(PromptShape.line.settled(width: 0, room: 240, breaks: false) == .line)
        #expect(PromptShape.line.settled(width: 240, room: 240, breaks: false) == .line)
        #expect(PromptShape.line.settled(width: 241, room: 240, breaks: false) == .page)
        #expect(PromptShape.line.settled(width: 12, room: 240, breaks: true) == .page)
        #expect(PromptShape.line.settled(width: 0, room: 240, breaks: false, holdsRow: true) == .page)
    }

    @Test("A box closes only on words that are clear of the end of the line, so an edge never flickers")
    func closes() {
        #expect(PromptShape.page.settled(width: 239, room: 240, breaks: false) == .page)
        #expect(PromptShape.page.settled(width: 240 - PromptShape.slack, room: 240, breaks: false) == .line)
        for width in stride(from: 0.0, through: 300, by: 0.5) {
            for shape in [PromptShape.line, .page] {
                let once = shape.settled(width: width, room: 240, breaks: false)
                #expect(once.settled(width: width, room: 240, breaks: false) == once)
            }
        }
    }

    @Test("One line at the usual size makes the box as tall as it says, and larger type keeps its air")
    func air() {
        #expect(PromptShape.air(line: 22) * 2 + 22 == PromptShape.least)
        #expect(PromptShape.air(line: 60) == PromptShape.buttonInset)
    }
}
