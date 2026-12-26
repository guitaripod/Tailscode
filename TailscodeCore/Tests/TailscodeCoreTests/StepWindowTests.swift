import CodingAgentKit
import Testing

@testable import TailscodeCore

@Suite("Steps an opened run draws")
struct StepWindowTests {
    private func edit(_ lines: Int, width: Int = 20) -> ToolCall {
        let line = String(repeating: "x", count: width)
        return ToolCall(
            id: "e", name: "Edit", status: .completed,
            input: .object([
                "file_path": .string("/r/a.swift"),
                "new_string": .string(
                    Array(repeating: line, count: lines).joined(separator: "\n")),
            ]))
    }

    @Test("A short run is drawn whole")
    func shortRunIsWhole() {
        #expect(StepWindow.start(lines: [], pages: 1) == 0)
        #expect(StepWindow.start(lines: [5, 5, 5], pages: 1) == 0)
        #expect(StepWindow.start(lines: [500], pages: 1) == 0)
    }

    @Test("What a page draws does not grow with the run", arguments: [10, 100, 1_000, 5_000])
    func pageIsBounded(steps: Int) {
        let most = StepWindow.lines(of: edit(5_000, width: 5_000))
        for each in [1, 7, 60, most] {
            let lines = Array(repeating: each, count: steps)
            let start = StepWindow.start(lines: lines, pages: 1)
            let drawn = lines[start...].reduce(0, +)
            #expect(start < steps)
            #expect(drawn < StepWindow.chunksPerPage * (StepWindow.chunkLines + most))
        }
    }

    @Test("Each page opens earlier steps until the first one is drawn")
    func pagesReachTheFirstStep() {
        let lines = Array(repeating: 9, count: 200)
        var start = StepWindow.start(lines: lines, pages: 1)
        var pages = 1
        while start > 0 {
            pages += 1
            let next = StepWindow.start(lines: lines, pages: pages)
            #expect(next < start)
            start = next
        }
        #expect(pages > 2)
    }

    @Test("A step that arrives takes away nothing above it until a chunk has filled")
    func growthHoldsTheTop() {
        var lines = Array(repeating: 6, count: 100)
        var moves = 0
        var start = StepWindow.start(lines: lines, pages: 1)
        for _ in 0..<100 {
            lines.append(6)
            let next = StepWindow.start(lines: lines, pages: 1)
            #expect(next >= start)
            if next != start { moves += 1 }
            start = next
        }
        #expect(moves == 10)
    }

    @Test("A step weighs what it draws and never more than its row would show")
    func weights() {
        #expect(StepWindow.lines(of: edit(10)) == 13)
        #expect(StepWindow.lines(of: edit(100_000)) == StepWindow.lines(of: edit(5_000)))
        #expect(StepWindow.lines(of: "a\n\nb", limit: 9) == 3)
        #expect(StepWindow.lines(of: String(repeating: "x", count: 480), limit: 99) == 10)
        #expect(StepWindow.lines(of: "", limit: 9) == 0)
    }

    @Test("A minified line is cut and an ordinary one is left alone")
    func clipping() {
        let short = String(repeating: "é", count: StepWindow.lineCharacters)
        #expect(StepWindow.clipped(short) == short)
        #expect(StepWindow.clipped(short + "xx").count == StepWindow.lineCharacters + 1)
    }

    @Test("Labels share out every line of an edit, a few each, whatever the letters weigh")
    func labelsCoverEveryLine() {
        for count in [0, 1, 3, 4, 5, 8, 79, 80] {
            let lines = (0..<count).map { $0 % 3 == 0 ? "" : "+ 👩‍👩‍👧 é \($0)" }
            let text = Array(lines.joined(separator: "\n").utf16)
            let shares = StepWindow.labels(of: lines).map { String(decoding: text[$0], as: UTF16.self) }
            #expect(shares.count == (count + StepWindow.labelLines - 1) / StepWindow.labelLines)
            #expect(shares.joined(separator: "\n") == lines.joined(separator: "\n"))
            #expect(shares.allSatisfy { $0.count(where: { $0 == "\n" }) < StepWindow.labelLines })
        }
    }
}
