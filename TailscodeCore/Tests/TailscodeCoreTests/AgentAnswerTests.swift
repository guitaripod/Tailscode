import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// What a finished agent is shown to have said is what it came back with. One sent into the
/// background answers its call at once with a receipt the harness wrote for the model, and that
/// receipt is nobody's answer.
struct AgentAnswerTests {
    private static let receipt = """
        Async agent launched successfully. (This tool result is internal metadata — never quote or \
        paste any part of it, including the agentId below, into a user-facing reply.)
        agentId: a1b2c3 (internal ID - do not mention to user.)
        """

    private func call(_ output: String?, name: String = "Agent", background: BackgroundOutcome? = nil) -> ToolCall {
        ToolCall(
            id: "call", name: name, status: .completed,
            input: .object(["description": .string("Translate")]), output: output, background: background)
    }

    @Test func aReceiptIsNoAnswer() {
        #expect(call(Self.receipt).agentAnswer == nil)
        #expect(call(nil).agentAnswer == nil)
    }

    @Test func whatCameBackLaterIsTheAnswer() {
        let back = BackgroundOutcome(status: .completed, summary: "Agent finished", result: "All 214 keys are in.")
        #expect(call(Self.receipt, background: back).agentAnswer == "All 214 keys are in.")
        #expect(
            call(Self.receipt, background: BackgroundOutcome(status: .failed, summary: "It ran out of time."))
                .agentAnswer == "It ran out of time.")
        #expect(call(Self.receipt, background: BackgroundOutcome(status: .stopped)).agentAnswer == nil)
    }

    @Test func anAgentThatWasWaitedForAnswersInItsOwnOutput() {
        #expect(call("Both files pass the check.").agentAnswer == "Both files pass the check.")
    }

    @Test func aStepInTheBrainShowsTheAnswerOnceItLandsAndNeverTheReceipt() throws {
        func turn(_ background: BackgroundOutcome?) -> [ChatMessage] {
            let at = Date(timeIntervalSince1970: 0)
            return [
                ChatMessage(
                    id: "ask", role: .user, agentType: .claudeCode,
                    parts: [MessagePart(id: "t", kind: .text("Translate it"))], createdAt: at, completedAt: at),
                ChatMessage(
                    id: "work", role: .assistant, agentType: .claudeCode,
                    parts: [
                        MessagePart(id: "c", kind: .tool(call(Self.receipt, background: background))),
                        MessagePart(id: "d", kind: .text("Sent.")),
                    ], createdAt: at.addingTimeInterval(1), completedAt: at.addingTimeInterval(2)),
            ]
        }
        let cache = NeuralTurnCache()
        func step(_ background: BackgroundOutcome?) throws -> NeuralStep {
            try #require(
                cache.partition(messages: turn(background), running: false).first?.steps.first { $0.call != nil })
        }
        let sent = try step(nil)
        #expect(sent.outputLines.isEmpty)
        #expect(sent.call?.call.output == nil)
        let back = try step(BackgroundOutcome(status: .completed, result: "All 214 keys are in.\nThe check passes."))
        #expect(back.outputLines == ["All 214 keys are in.", "The check passes."])
        #expect(NeuralBrowse.outputText(of: back) == "All 214 keys are in.\nThe check passes.")
    }

    @Test func aRowShowsTheAnswerOfAnAgentAndTheWordsOfAnyOtherTool() {
        let sent = call(
            Self.receipt, background: BackgroundOutcome(status: .completed, result: "All 214 keys are in."))
        #expect(sent.shownOutput(sent.summary) == "All 214 keys are in.")
        let out = call(Self.receipt)
        #expect(out.shownOutput(out.summary) == nil)
        let read = call(Self.receipt, name: "Read")
        #expect(read.shownOutput(read.summary) == read.summary.displayOutput)
        #expect(read.shownOutput(read.summary) != nil)
    }
}
