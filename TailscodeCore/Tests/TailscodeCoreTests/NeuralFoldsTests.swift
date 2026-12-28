import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("What of an account stands open")
struct NeuralFoldsTests {
    @Test("a press changes only what is under it")
    func pressesAreIndependent() {
        var folds = NeuralFolds()
        folds.toggle(line: "a", steps: ["1", "2"])
        let first = folds.press(step: "1")
        folds.toggle(line: "b", steps: ["3", "4"])
        let second = folds.press(step: "4")
        #expect(first && second)
        #expect(folds.isOpen(line: "a") && folds.isOpen(line: "b"))
        #expect(folds.openCards(in: ["1", "2"]) == ["1"])
        let shut = folds.press(step: "4")
        #expect(!shut)
        #expect(folds.showsCard(of: "1") && !folds.showsCard(of: "4"))
        #expect(folds.isOpen(line: "b"))
    }

    @Test("a folded line opens again as an index of its steps")
    func foldingPutsCardsAway() {
        var folds = NeuralFolds()
        folds.visit(step: "2", line: "a")
        folds.press(step: "1")
        folds.press(step: "9")
        folds.toggle(line: "a", steps: ["1", "2"])
        #expect(!folds.isOpen(line: "a"))
        folds.toggle(line: "a", steps: ["1", "2"])
        #expect(folds.openCards(in: ["1", "2"]).isEmpty)
        #expect(folds.showsCard(of: "9"))
    }

    @Test("a walk leaves its lines open and one card, never a card a press opened")
    func visits() {
        var folds = NeuralFolds()
        folds.press(step: "1")
        folds.visit(step: "2", line: "a")
        folds.visit(step: "3", line: "b")
        #expect(folds.isOpen(line: "a") && folds.isOpen(line: "b"))
        #expect(!folds.showsCard(of: "2") && folds.showsCard(of: "3") && folds.showsCard(of: "1"))
        folds.visit(step: nil, line: nil)
        #expect(folds.lines == ["a", "b"] && folds.cards == ["1"] && folds.visited == nil)
        folds.visit(step: "1", line: "a")
        folds.visit(step: nil, line: nil)
        #expect(folds.showsCard(of: "1"))
        let shut = folds.press(step: "1")
        #expect(!shut)
    }

    @Test("any run of presses is undone by the same presses")
    func pressesUndo() {
        var folds = NeuralFolds()
        var random = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let before = folds
            let step = "\(Int.random(in: 0..<12, using: &random))"
            folds.press(step: step)
            #expect(folds.showsCard(of: step) != before.showsCard(of: step))
            #expect(folds.cards.symmetricDifference(before.cards) == [step])
            #expect(folds.lines == before.lines)
        }
        folds.foldAll()
        #expect(folds == NeuralFolds())
    }

    @Test("a page of the whole turn shows it whole, and the card behind it goes back to its start")
    func wholePage() throws {
        let was = NeuralListStart.override
        defer { NeuralListStart.override = was }
        NeuralListStart.override = .said
        let turns = NeuralTurns.partition(messages: NeuralDemo.conversation(), running: false)
        let turn = try #require(turns.last)
        var model = NeuralBrainModel(turn: turn)
        model.startList()
        #expect(model.stepList.isSaidOnly)
        let let_go = model.openWhole()
        #expect(let_go && !model.stepList.isFiltered)
        #expect(!model.account().isNarrowed(by: model.stepList))
        model.closeWhole()
        #expect(model.stepList.isSaidOnly)
        model.browse(.failedToggle)
        let narrowed = model.openWhole()
        #expect(!narrowed && model.stepList.isNarrowed)
    }
}
