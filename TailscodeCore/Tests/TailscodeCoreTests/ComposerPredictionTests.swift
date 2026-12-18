import Testing
import CodingAgentKit
import Foundation

@testable import TailscodeCore

@Suite struct ComposerPredictionTests {
    @Test func aCleanGuessIsOneLineAndQuietWhenSilent() {
        #expect(ComposerPrediction.clean("Fix the timeout in the reconnect test.") == "Fix the timeout in the reconnect test.")
        #expect(ComposerPrediction.clean("SKIP") == nil)
        #expect(ComposerPrediction.clean("skip.") == nil)
        #expect(ComposerPrediction.clean("") == nil)
        #expect(ComposerPrediction.clean(nil) == nil)
        #expect(ComposerPrediction.clean(String(repeating: "a", count: 161)) == nil)
        #expect(ComposerPrediction.clean("\"Run the tests\"") == "Run the tests")
        #expect(ComposerPrediction.clean("1. Run the tests") == "Run the tests")
        #expect(ComposerPrediction.clean("- Run the tests") == "Run the tests")
        #expect(ComposerPrediction.clean("assistant: Run the tests") == nil)
        #expect(ComposerPrediction.clean("<think>maybe</think>Run the tests") == "Run the tests")
        #expect(ComposerPrediction.clean("把那两个断言也改一下。") == "把那两个断言也改一下。")
    }

    @Test func anEchoOfTheAssistantIsNotAGhost() {
        #expect(ComposerPrediction.clean("What would you like to change?", assistant: "I can help — what would you like to change?") == nil)
        #expect(ComposerPrediction.clean("I can help — what would you like to change?", assistant: "I can help — what would you like to change?") == nil)
        #expect(ComposerPrediction.clean("Run the tests now.", assistant: "I can help — what would you like to change?") == "Run the tests now.")
    }

    @Test func anAnswerToTheAssistantsQuestionIsAGhost() {
        let asked = "The tests pass and the fix is pushed. The remaining question is whether to ship 1.12.2 now or wait for the nightly build."
        #expect(ComposerPrediction.clean("Ship it now", assistant: asked) == "Ship it now")
        #expect(ComposerPrediction.clean("Yes, wait for the nightly one", assistant: asked) == "Yes, wait for the nightly one")
    }

    @Test func aSettledTurnAsksOnceUntilTheBoxIsEmpty() {
        var desk = ComposerPredictionDesk()
        desk.show(session: "s1")
        #expect(ComposerPredictionDesk.mayAsk(turnSettled: true, boxEmpty: false, hasDraft: false, waitingOnPerson: false, hasAnswer: true) == false)
        #expect(ComposerPredictionDesk.mayAsk(turnSettled: true, boxEmpty: true, hasDraft: true, waitingOnPerson: false, hasAnswer: true) == false)
        #expect(ComposerPredictionDesk.mayAsk(turnSettled: true, boxEmpty: true, hasDraft: false, waitingOnPerson: true, hasAnswer: true) == false)
        #expect(ComposerPredictionDesk.mayAsk(turnSettled: false, boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true) == false)
        #expect(ComposerPredictionDesk.mayAsk(turnSettled: true, boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: false) == false)
        let token = desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true)
        #expect(token != nil)
        #expect(desk.isAsking)
        #expect(desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true) == nil)
        #expect(desk.receive("Run the tests.", assistant: "Done.", token: token!) == true)
        #expect(desk.suggestion == "Run the tests.")
        #expect(desk.accept() == "Run the tests.")
        #expect(desk.suggestion == nil)
        #expect(desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true) == nil)
    }

    @Test func aLateAnswerForAnOldAskIsIgnored() {
        var desk = ComposerPredictionDesk()
        desk.show(session: "s1")
        let first = desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true)!
        desk.dismiss()
        #expect(desk.receive("Run the tests.", token: first) == false)
        #expect(desk.suggestion == nil)
        desk.show(session: "s2")
        #expect(desk.receive("Run the tests.", token: first) == false)
        #expect(desk.suggestion == nil)
        #expect(desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true) != nil)
    }

    @Test func typingDismissesAndTheNextTurnMayOfferAgain() {
        var desk = ComposerPredictionDesk()
        desk.show(session: "s1")
        let token = desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true)!
        _ = desk.receive("Fix it.", token: token)
        desk.boxChanged(hasWords: true)
        #expect(desk.suggestion == nil)
        desk.boxChanged(hasWords: false)
        #expect(desk.suggestion == "Fix it.")
        desk.boxChanged(hasWords: true)
        #expect(desk.suggestion == nil)
        desk.turnStarted()
        let next = desk.settled(turn: "t2", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true)
        #expect(next != nil)
        #expect(desk.receive("SKIP", token: next!) == false)
        #expect(desk.settled(turn: "t2", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true) == nil)
    }

    @Test func deletingAnAcceptedLineBringsTheGhostBack() {
        var desk = ComposerPredictionDesk()
        desk.show(session: "s1")
        let token = desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true)!
        _ = desk.receive("Fix the timeout.", assistant: "One failure remains.", token: token)
        #expect(desk.suggestion == "Fix the timeout.")
        #expect(desk.accept() == "Fix the timeout.")
        #expect(desk.suggestion == nil)
        desk.boxChanged(hasWords: true)
        #expect(desk.suggestion == nil)
        desk.boxChanged(hasWords: false)
        #expect(desk.suggestion == "Fix the timeout.")
        #expect(desk.accept() == "Fix the timeout.")
        desk.boxChanged(hasWords: true)
        desk.boxChanged(hasWords: false)
        #expect(desk.suggestion == "Fix the timeout.")
    }

    @Test func aSilentModelIsNotAskedAgainForTheSameTurn() {
        var desk = ComposerPredictionDesk()
        desk.show(session: "s1")
        let token = desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true)!
        #expect(desk.receive("SKIP", token: token) == false)
        desk.boxChanged(hasWords: true)
        desk.boxChanged(hasWords: false)
        #expect(desk.suggestion == nil)
        #expect(desk.settled(turn: "t1", boxEmpty: true, hasDraft: false, waitingOnPerson: false, hasAnswer: true) == nil)
    }

    private func message(_ id: String, _ role: MessageRole, _ text: String) -> ChatMessage {
        ChatMessage(
            id: id, role: role, agentType: .claudeCode,
            parts: [MessagePart(id: "p-" + id, kind: .text(text))],
            createdAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func aSettledTurnIsOnlyAnIdleAnsweredConversation() {
        var state = ConversationState(
            messages: [
                message("u1", .user, "Fix the tests."),
                message("a1", .assistant, "Fixed them."),
            ],
            status: .idle, connection: .live, hasLoadedTranscript: true)
        #expect(ComposerPrediction.settledTurn(in: state)?.turn == "a1")
        #expect(ComposerPrediction.settledTurn(in: state)?.assistant == "Fixed them.")
        state.status = .running
        #expect(ComposerPrediction.settledTurn(in: state) == nil)
        state.status = .idle
        state.queue = [QueuedPrompt(id: "q1", text: "next")]
        #expect(ComposerPrediction.settledTurn(in: state) == nil)
        state.queue = []
        state.messages.append(message("u2", .user, "Thanks."))
        #expect(ComposerPrediction.settledTurn(in: state) == nil)
    }
}
