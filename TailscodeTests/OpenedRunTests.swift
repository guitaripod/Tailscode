import CodingAgentKit
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// An opened run is built inside one row on the main thread, so what it builds is held to a page
/// however long the run is, and a step that arrives costs that step alone.
@MainActor
struct OpenedRunTests {
    private func edit(_ index: Int, lines: Int = 70) -> ActivityStep {
        let body = (0..<lines).map { "    let value\($0) = table[\($0)] + 0x1F * 1.5e-3" }
            .joined(separator: "\n")
        return .tool(
            ToolCall(
                id: "edit-\(index)", name: "Edit", status: .completed,
                input: .object([
                    "file_path": .string("/r/Sources/File\(index).swift"),
                    "new_string": .string(body),
                ])))
    }

    private func card(_ steps: [ActivityStep], expanded: Bool = true) -> SubagentCard {
        SubagentCard(
            agentID: "a", title: "Rename the table", agentType: "general-purpose", isActive: true,
            isCompleted: false, updatedAt: Date(timeIntervalSince1970: 0), expanded: expanded,
            isLoading: false, steps: steps, report: nil)
    }

    private func labels(in view: UIView) -> [UILabel] {
        ((view as? UILabel).map { [$0] } ?? []) + view.subviews.flatMap(labels)
    }

    private func characters(in view: UIView) -> Int {
        labels(in: view).reduce(0) { $0 + ($1.attributedText?.length ?? 0) }
    }

    private let mostLabels = 110
    private let mostCharacters = 20_000

    @Test("An agent's opened card builds a page of labels, however long it worked", arguments: [16, 160])
    func subagentCardIsBounded(edits: Int) {
        let cell = SubagentCardCell(frame: CGRect(x: 0, y: 0, width: 393, height: 100))
        cell.configure(card((0..<edits).map { edit($0) }), onToggle: {})
        let count = labels(in: cell).count
        #expect(count < mostLabels, "\(edits) edits built \(count) labels in one row")
        #expect(characters(in: cell) > 2_000)
        #expect(characters(in: cell) < mostCharacters)
    }

    @Test("An opened run of tool calls builds a page of labels", arguments: [16, 160])
    func activityGroupIsBounded(edits: Int) {
        let cell = ActivityGroupCell(frame: CGRect(x: 0, y: 0, width: 393, height: 100))
        cell.configure(
            steps: (0..<edits).map { edit($0) }, expanded: true, streaming: false, compact: true,
            onToggle: {})
        let count = labels(in: cell).count
        #expect(count < mostLabels, "\(edits) edits built \(count) labels in one row")
        #expect(characters(in: cell) > 2_000)
        #expect(characters(in: cell) < mostCharacters)
    }

    @Test("A minified line is cut before it is laid out")
    func minifiedLineIsCut() {
        let step = ActivityStep.tool(
            ToolCall(
                id: "w", name: "Write", status: .completed,
                input: .object([
                    "file_path": .string("/r/app.js"),
                    "content": .string(String(repeating: "a=1;", count: 9_000)),
                ])))
        let cell = SubagentCardCell(frame: CGRect(x: 0, y: 0, width: 393, height: 100))
        cell.configure(card([step]), onToggle: {})
        let longest = labels(in: cell).compactMap { $0.attributedText?.length }.max() ?? 0
        #expect(longest > 100)
        #expect(longest < 1_000)
    }

    @Test("A short edit is one washed label for what left and one for what arrived")
    func editIsTwoLabels() throws {
        let step = ActivityStep.tool(
            ToolCall(
                id: "e", name: "Edit", status: .completed,
                input: .object([
                    "file_path": .string("/r/a.swift"),
                    "old_string": .string("let a = 1\n\nlet b = 2"),
                    "new_string": .string("let a = 3"),
                ])))
        let washed = labels(in: ToolStepRenderer().view(for: step)).filter {
            $0.backgroundColor != nil && $0.backgroundColor != .clear
        }
        try #require(washed.count == 2)
        #expect(washed[0].attributedText?.string == "- let a = 1\n- \n- let b = 2")
        #expect(washed[1].attributedText?.string == "+ let a = 3")
        #expect(washed[0].backgroundColor == Theme.Color.diffBackground(.removed))
        #expect(washed[1].backgroundColor == Theme.Color.diffBackground(.added))
    }

    @Test("A long edit is drawn a few lines to a label, in the ink it would have as one text")
    func longEditIsSharedOut() throws {
        let lines = ["/* first"] + (1..<30).map { "still \($0) let" } + ["end */", "let a = 1"]
        let step = ActivityStep.tool(
            ToolCall(
                id: "e", name: "Write", status: .completed,
                input: .object([
                    "file_path": .string("/r/a.swift"),
                    "content": .string(lines.joined(separator: "\n")),
                ])))
        let washed = labels(in: ToolStepRenderer().view(for: step)).filter {
            $0.backgroundColor == Theme.Color.diffBackground(.added)
        }
        let texts = washed.compactMap(\.attributedText)
        #expect(texts.map(\.string).joined(separator: "\n") == lines.map { "+ \($0)" }.joined(separator: "\n"))
        #expect(texts.allSatisfy { $0.string.split(separator: "\n").count <= StepWindow.labelLines })
        let whole = CodeBlockCell.diffAttributed(
            lines.map { "+ \($0)" }.joined(separator: "\n"), language: "swift",
            font: Theme.Ramp.font(.toolOutput))
        var start = 0
        for text in texts {
            #expect(text.isEqual(to: whole.attributedSubstring(from: NSRange(location: start, length: text.length))))
            start += text.length + 1
        }
    }

    @Test("A step that arrives leaves the steps already standing as they are")
    func arrivalKeepsStandingSteps() {
        let renderer = ToolStepRenderer()
        let stack = UIStackView()
        renderer.draw((0..<3).map { edit($0, lines: 4) }, pages: 1, into: stack)
        let before = stack.arrangedSubviews
        renderer.draw((0..<4).map { edit($0, lines: 4) }, pages: 1, into: stack)
        #expect(stack.arrangedSubviews.count == 4)
        #expect(zip(before, stack.arrangedSubviews).allSatisfy { $0 === $1 })
        renderer.draw(
            [edit(0, lines: 4), edit(9, lines: 4), edit(2, lines: 4)], pages: 1, into: stack)
        #expect(stack.arrangedSubviews.count == 3)
        #expect(stack.arrangedSubviews[0] === before[0])
        #expect(stack.arrangedSubviews[1] !== before[1])
        #expect(stack.arrangedSubviews[2] === before[2])
        renderer.clear(stack)
        #expect(stack.arrangedSubviews.isEmpty)
    }

    @Test("The line over an opened run opens a page more until the first step is drawn")
    func earlierStepsOpen() throws {
        let renderer = ToolStepRenderer()
        let stack = UIStackView(frame: CGRect(x: 0, y: 0, width: 340, height: 4_000))
        stack.axis = .vertical
        let steps = (0..<12).map { edit($0) }
        var pages = 1
        var presses = 0
        func draw() {
            renderer.draw(steps, pages: pages, into: stack) { pages += 1 }
            stack.frame.size.height = stack.systemLayoutSizeFitting(
                CGSize(width: 340, height: 0), withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel).height
            stack.layoutIfNeeded()
        }
        draw()
        #expect(stack.arrangedSubviews.count < steps.count)
        while let row = stack.arrangedSubviews.first, row.accessibilityTraits == .button,
            presses < steps.count
        {
            #expect(renderer.handleTap(at: CGPoint(x: row.frame.midX, y: row.frame.midY), in: stack))
            presses += 1
            #expect(pages == presses + 1)
            draw()
        }
        #expect(presses > 0)
        #expect(stack.arrangedSubviews.count == steps.count)
    }

    @Test("A folded card holds none of its steps")
    func foldedCardIsEmpty() {
        let cell = SubagentCardCell(frame: CGRect(x: 0, y: 0, width: 393, height: 100))
        let steps = (0..<4).map { edit($0) }
        cell.configure(card(steps), onToggle: {})
        let opened = characters(in: cell)
        cell.configure(card(steps, expanded: false), onToggle: {})
        #expect(characters(in: cell) < opened / 10)
    }
}
