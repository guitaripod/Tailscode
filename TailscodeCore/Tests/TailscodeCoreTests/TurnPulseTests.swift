import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct TurnPulseTests {
    private func step(_ index: Int, printed: Int = 0, status: NeuralStatus = .ok, detail: String = "") -> NeuralStep {
        let call = ToolCall(
            id: "c\(index)", name: "Bash", status: .completed, output: String(repeating: "x", count: printed))
        return NeuralStep(
            id: "m:\(index)", index: index, zone: .shell, status: status, group: index, messageID: "m",
            at: ReadingFixtures.start, title: "Bash", detail: detail, call: NeuralStepCall(call))
    }

    private func pulse(_ steps: [NeuralStep], outcome: NeuralOutcome = .settled) -> TurnPulse? {
        let turn = NeuralTurn(
            id: "t", steps: steps, answerPartIDs: ["a"], outcome: outcome, startedAt: ReadingFixtures.start, endedAt: nil)
        return TurnPulse.read(turn, line: NeuralReading.line(for: turn))
    }

    @Test func aBeatStandsAsTallAsThereIsOfItsStep() throws {
        let read = try #require(pulse([step(0, printed: 100), step(1, printed: 10_000), step(2, printed: 2_500)]))
        #expect(read.beats.map(\.size) == [100, 10_000, 2_500])
        #expect(read.beats.map(\.reach) == [0.1, 1, 0.5])
        #expect(read.beats.map(\.ordinal) == [1, 2, 3] && read.count == 3)
    }

    @Test func aStepThatPrintedNothingStandsOnTheFloor() throws {
        #expect(try #require(pulse([step(0), step(1)])).beats.map(\.reach) == [0, 0])
    }

    @Test func aStepStillGoingIsLive() throws {
        let read = try #require(pulse([step(0), step(1, status: .running)], outcome: .running))
        #expect(read.isRunning && read.beats.last?.tone == .live)
    }

    @Test func aFileTheTitleNamesIsNotNamedAgain() throws {
        let path = "/Users/dev/pulse/Reconnect.swift"
        let call = ToolCall(
            id: "c", name: "Read", status: .completed, input: .object(["file_path": .string(path)]), output: "let a = 1")
        let step = NeuralStep(
            id: "m:0", index: 0, zone: .sense, group: 0, messageID: "m", title: "Read", detail: path,
            call: NeuralStepCall(call))
        let beat = try #require(pulse([step])?.beats.first)
        #expect(beat.title.contains("Reconnect.swift"))
        #expect(beat.detail == nil)
    }

    @Test func aChangeSaysItsLines() throws {
        let step = NeuralStep(id: "m:0", index: 0, zone: .act, group: 0, messageID: "m", title: "Edit", added: 12, removed: 3)
        #expect(pulse([step])?.beats.first?.tally == "+12 \u{2212}3")
    }

    @Test func aLongTurnFoldsIntoWhatThereIsRoomForAndLosesNoStep() throws {
        let steps = (0..<1_037).map { step($0, printed: $0, status: $0 == 500 ? .waitingApproval : .ok) }
        let read = try #require(pulse(steps, outcome: .running))
        #expect(read.beats.count == TurnPulse.limit)
        #expect(read.beats.first?.steps.lowerBound == 0 && read.beats.last?.steps.upperBound == 1_036)
        #expect(zip(read.beats, read.beats.dropFirst()).allSatisfy { $0.steps.upperBound + 1 == $1.steps.lowerBound })
        #expect(read.beats.contains { $0.id == "m:500" && $0.tone == .attention })
    }

    @Test func aTurnThatOnlyAnsweredHasNone() { #expect(pulse([]) == nil) }
}
