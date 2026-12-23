import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("What a conversation's Megatron waits on, read from its state")
struct NeuralAwaitingStateTests {
    private typealias NF = NeuralTurnFixtures

    private static func ask(_ id: String, named name: String = "AskUserQuestion") -> MessagePart.Kind {
        .tool(ToolCall(id: id, name: name, status: .running, input: .object([:])))
    }

    private static func run(_ id: String, _ name: String) -> MessagePart.Kind {
        .tool(ToolCall(id: id, name: name, status: .running, input: .object([:])))
    }

    private static func question(_ id: String) -> QuestionRequest {
        QuestionRequest(
            id: id, sessionID: "s",
            questions: [.init(question: "Keep them signed in?", header: "", options: [])])
    }

    private static func state(
        _ messages: [ChatMessage], status: BackendStatus = .idle,
        permissions: [PermissionRequest] = [], questions: [QuestionRequest] = [],
        interruption: TurnInterruption? = nil
    ) -> ConversationState {
        ConversationState(
            messages: messages, status: status, pendingPermissions: permissions,
            pendingQuestions: questions, interruption: interruption)
    }

    @Test("a turn that ended on a question needs the person until it is answered, and is done after that")
    func endedOnAQuestion() throws {
        let messages = [NF.user(0), NF.message(1, [NF.bash("ls", out: ["a"]), Self.ask("q")])]
        let asking = Self.state(messages, questions: [Self.question("q")])
        let turn = try #require(
            NeuralTurns.partition(messages: messages, running: false, awaiting: NeuralAwaiting(asking)).last)
        #expect(turn.outcome == .settled && turn.steps.last?.status == .waitingAnswer)
        #expect(NeuralVerdict.read(turn).verdict == .needsYou)
        let model = BrainFixtures.model(turn)
        let card = model.brainCard(now: Date(timeIntervalSince1970: 1_000_100))
        #expect(card.verdict == .needsYou && card.headline.piece(.state)?.text == "waiting for you")
        let account = AccountFixtures.account(model, answer: nil)
        let vitals = account.vitals(now: Date(timeIntervalSince1970: 1_000_100))
        #expect(account.header.pillWord == "Needs you")
        #expect(vitals.statusLine == "Waiting for you" && vitals.sentence == "Waiting for you")

        let answered = messages + [NF.user(2, "Keep them"), NF.message(3, [.text("Done.")])]
        let after = NeuralTurns.partition(
            messages: answered, running: false, awaiting: NeuralAwaiting(Self.state(answered)))
        #expect(after.map { NeuralVerdict.read($0).verdict } == [.done, .done])
    }

    @Test("a turn that failed or was cut off waits on nobody, whatever it had asked")
    func endedBeforeTheAnswer() throws {
        let messages = [NF.user(0), NF.message(1, [Self.ask("q")])]
        let cut = TurnInterruption(
            turnID: "turn", prompt: "go", startedAt: Date(timeIntervalSince1970: 1),
            detectedAt: Date(timeIntervalSince1970: 2))
        let state = Self.state(messages, questions: [Self.question("q")], interruption: cut)
        let turn = try #require(
            NeuralTurns.partition(messages: messages, running: false, awaiting: NeuralAwaiting(state)).last)
        #expect(turn.outcome == .interrupted && NeuralVerdict.read(turn).verdict == .stopped)
    }

    @Test("a permission marks the call it names, or the newest call of its tool, and never the same call twice")
    func permissions() {
        let messages = [
            NF.user(0), NF.message(1, [Self.run("a", "Bash"), Self.run("b", "Edit"), Self.run("c", "Bash")]),
        ]
        func approvals(_ requests: [PermissionRequest]) -> Set<String> {
            NeuralAwaiting(Self.state(messages, status: .running, permissions: requests)).approvals
        }
        #expect(approvals([PermissionRequest(id: "a", sessionID: "s", toolName: "Bash")]) == ["a"])
        #expect(approvals([PermissionRequest(id: "p1", sessionID: "s", toolName: "bash")]) == ["p1", "c"])
        #expect(
            approvals([
                PermissionRequest(id: "p1", sessionID: "s", toolName: "Bash"),
                PermissionRequest(id: "p2", sessionID: "s", toolName: "Bash"),
            ]) == ["p1", "p2", "c", "a"])
        #expect(approvals([PermissionRequest(id: "p1", sessionID: "s", toolName: "Write")]) == ["p1", "c"])
        #expect(approvals([PermissionRequest(id: "p1", sessionID: "s")]) == ["p1", "c"])
    }

    @Test("a question that names no call marks the call that asks, and a permission beside it another one")
    func unnamedQuestion() {
        let messages = [NF.user(0), NF.message(1, [Self.run("a", "bash"), Self.ask("call", named: "question")])]
        let awaiting = NeuralAwaiting(
            Self.state(
                messages, status: .running, permissions: [PermissionRequest(id: "p", sessionID: "s")],
                questions: [Self.question("que_1")]))
        #expect(awaiting.answers == ["que_1", "call"])
        #expect(awaiting.approvals == ["p", "a"])
    }

    @Test("nothing from before the person last spoke is marked")
    func onlySinceThePersonSpoke() {
        let messages = [
            NF.user(0), NF.message(1, [Self.run("old", "Bash")]), NF.user(2), NF.message(3, [.text("On it.")]),
        ]
        let awaiting = NeuralAwaiting(
            Self.state(messages, status: .running, permissions: [PermissionRequest(id: "p", sessionID: "s", toolName: "Bash")]),
            stalled: true)
        #expect(awaiting.approvals == ["p"] && awaiting.stalled.isEmpty)
    }

    @Test("a stuck turn marks its newest running call, and a turn cut off marks itself and its last words")
    func stuckAndCutOff() {
        let messages = [NF.user(0), NF.message(1, [Self.run("a", "Bash")]), NF.message(2, [Self.run("b", "Bash")])]
        #expect(NeuralAwaiting(Self.state(messages, status: .running), stalled: true).stalled == ["b"])
        #expect(NeuralAwaiting(Self.state(messages, status: .running)) == .none)
        let cut = TurnInterruption(
            turnID: "turn", prompt: "go", startedAt: Date(timeIntervalSince1970: 1),
            detectedAt: Date(timeIntervalSince1970: 2))
        #expect(NeuralAwaiting(Self.state(messages, interruption: cut)).interrupted == ["turn", "m2"])
    }
}
