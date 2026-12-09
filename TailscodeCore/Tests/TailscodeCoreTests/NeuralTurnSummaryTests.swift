import Foundation
import Testing
@testable import TailscodeCore

@Suite("Turn summary")
struct NeuralTurnSummaryTests {
    private func model(says: Int, tools: Int) -> NeuralBrainModel {
        var steps: [NeuralStep] = []
        for index in 0..<says {
            steps.append(
                NeuralStep(
                    id: "m:say\(index)", index: index, zone: .say, group: index, messageID: "m",
                    title: "Said", text: "Stage \(index) is done."))
        }
        for index in says..<(says + tools) {
            steps.append(
                NeuralStep(
                    id: "m:tool\(index)", index: index, zone: .shell, group: index, messageID: "m",
                    title: "Bash",
                    detail: "cd /Users/marcus/Dev/ios/Crucible && xcodebuild -scheme CrucibleIOS build"
                ))
        }
        let turn = NeuralTurn(
            id: "m", steps: steps, outcome: .settled,
            startedAt: Date(timeIntervalSince1970: 0), endedAt: Date(timeIntervalSince1970: 600),
            modelID: "opencode-go/deepseek-v4.1-flash")
        return NeuralBrainModel(turn: turn)
    }

    @Test func aLongTurnReadsAsItsTitleStagesAndCounts() {
        let lines = NeuralTurnSummary.lines(
            model: model(says: 2, tools: 10), prompt: "Build a Discovery tab",
            answer: "The build passed.")
        let text = lines.joined(separator: "\n")
        #expect(lines.first?.contains("In short") == true)
        #expect(lines.contains { $0.hasPrefix("- ") })
        #expect(text.contains("10 tools"))
        #expect(!text.contains("cd /Users"))
        #expect(!text.contains("[Bash"))
    }

    @Test func aTurnWithNothingSaidIsOnlyItsCounts() {
        let lines = NeuralTurnSummary.lines(
            model: model(says: 1, tools: 10), prompt: "Build a Discovery tab", answer: nil)
        #expect(lines.count == 1)
        #expect(lines[0].contains("10 tools"))
    }

    @Test func aTurnWithNoWorkHasNothingToSay() {
        let empty = NeuralBrainModel(turn: NeuralTurn(id: "m", outcome: .settled))
        #expect(NeuralTurnSummary.lines(model: empty, prompt: "Hello", answer: "Hi").isEmpty)
    }
}
