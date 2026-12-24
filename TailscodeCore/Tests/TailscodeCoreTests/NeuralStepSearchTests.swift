import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Neural step search")
struct NeuralStepSearchTests {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 31)
        }
    }

    private func steps(_ count: Int) -> [NeuralStep] {
        NeuralTurnCache(capacity: 8)
            .partitionList(messages: NeuralDemo.largeTurn(steps: count), running: false).flatMap(\.steps)
    }

    private func fresh(_ steps: [NeuralStep], _ query: String, live: Bool = false) -> [String] {
        var list = NeuralStepList(steps: steps, live: live)
        list.setSearch(query)
        return list.visibleRows.map(\.id)
    }

    @Test func needleAgreesWithLowercasedContains() {
        var dice = Dice(state: 7)
        let letters = Array("aAbBäÄрР -/é😀")
        for _ in 0..<20_000 {
            let text = String((0..<Int.random(in: 0...40, using: &dice)).map { _ in letters.randomElement(using: &dice)! })
            let words = String((0..<Int.random(in: 1...3, using: &dice)).map { _ in letters.randomElement(using: &dice)! })
            #expect(TextNeedle(words).isIn(text) == text.lowercased().contains(words.lowercased()), "\(words) in \(text)")
        }
    }

    @Test func needleReadsEitherSpellingOfAnAccentAndNothingForNoWords() {
        #expect(TextNeedle("PÄIVÄ").isIn("hyva\u{308}a\u{308} pa\u{308}iva\u{308}a\u{308}"))
        #expect(TextNeedle("pa\u{308}iva\u{308}").isIn("hyvää päivää"))
        #expect(!TextNeedle("paiva").isIn("päivä"))
        #expect(!TextNeedle("").isIn("anything"))
        #expect(!TextNeedle("a").isIn(""))
    }

    @Test func typingAndTakingBackFindsWhatAFreshSearchFinds() {
        let steps = steps(300)
        var list = NeuralStepList(steps: steps)
        for query in ["s", "sw", "swift", "swift b", "SWIFT B", "swift", "s", "build", "", "fail", "read", "zqxj", "zq"] {
            list.setSearch(query)
            #expect(list.visibleRows.map(\.id) == fresh(steps, query), "\(query)")
        }
    }

    @Test func aRunningTurnKeepsItsSearchTrue() {
        let steps = steps(200)
        var list = NeuralStepList(steps: Array(steps.prefix(20)), live: true)
        list.setSearch("swift")
        for count in stride(from: 21, through: steps.count, by: 7) {
            list.update(steps: Array(steps.prefix(count)), live: true)
            #expect(list.visibleRows.map(\.id) == fresh(Array(steps.prefix(count)), "swift", live: true))
        }
    }

    @Test func outputThatGrowsIsReadAgain() throws {
        var steps = steps(40)
        let at = try #require(steps.lastIndex { $0.call != nil })
        var list = NeuralStepList(steps: steps, live: true)
        list.setSearch("quokka")
        #expect(list.visibleCount == 0)
        var call = try #require(steps[at].call).call
        call.output = (call.output ?? "") + "\nand then a Quokka"
        steps[at].call = NeuralStepCall(call)
        list.update(steps: steps, live: true)
        #expect(list.visibleRows.map(\.id) == [steps[at].id])
    }

    @Test func aRowIsFoundByItsStep() {
        let steps = steps(120)
        let list = NeuralStepList(steps: steps)
        for (index, step) in steps.enumerated() { #expect(list.row(id: step.id)?.index == index) }
        #expect(list.row(id: "nobody") == nil)
    }

    @Test func findReadsATurnOnceItIsRead() throws {
        let turns = NeuralTurnCache(capacity: 8)
            .partitionList(messages: NeuralDemo.largeTurn(steps: 60), running: false)
        let turn = try #require(turns.first)
        let step = try #require(turn.steps.last { !$0.detail.isEmpty })
        #expect(turn.findWords.contains(step.detail))
        #expect(turn.firstStep(holding: TextNeedle(step.detail.uppercased()))?.detail.lowercased() == step.detail.lowercased())
    }
}
