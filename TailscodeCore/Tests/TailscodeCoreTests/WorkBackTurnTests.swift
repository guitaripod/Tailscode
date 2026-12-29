import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A reply to background work reporting back stays in the turn of the prompt that began it")
struct WorkBackTurnTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func message(_ id: String, _ role: MessageRole, _ kind: MessagePart.Kind, at offset: TimeInterval) -> ChatMessage {
        ChatMessage(
            id: id, role: role, agentType: .claudeCode, parts: [MessagePart(id: "p", kind: kind)],
            createdAt: start.addingTimeInterval(offset))
    }

    private var asked: ChatMessage { message("u1", .user, .text("give me the tweets"), at: 0) }
    private var answer: ChatMessage { message("a1", .assistant, .text("Here are the tweets."), at: 5) }
    private var report: ChatMessage {
        message(
            "n1", .system,
            .note(TranscriptNote(.workFinished("Wait for the store", work: .command, outcome: .cancelled))),
            at: 60)
    }
    private var reply: ChatMessage { message("a2", .assistant, .text("The watcher stopped."), at: 65) }

    @Test("the reply is more of the person's turn, and the answer to them stays in the chat")
    func oneTurn() {
        let all = [asked, answer, report, reply]
        #expect(NeuralTurnCache.groups(of: all).map { $0.map(\.id) } == [["a1", "n1", "a2"]])
        let turns = NeuralTurns.partition(messages: all, running: false)
        #expect(turns.count == 1)
        #expect(turns.first?.answerPartIDs == ["a1:p", "a2:p"])
    }

    @Test("a reply arriving after the note joins the turn the note is in")
    func streamed() {
        let cache = NeuralTurnCache()
        let before = cache.partitionList(messages: [asked, answer, report], running: false)
        #expect(before.count == 1)
        let all = [asked, answer, report, reply]
        let after = cache.partitionList(messages: all, running: true)
        #expect(after.count == 1)
        #expect(after.array == NeuralTurns.partition(messages: all, running: true))
    }

    @Test("any other note stays inside the turn it arrived in")
    func otherNotes() {
        let moved = message(
            "n2", .system,
            .note(TranscriptNote(.model(ModelSelection(providerID: "openai", modelID: "gpt"), effort: nil, previous: nil))),
            at: 30)
        let groups = NeuralTurnCache.groups(of: [asked, answer, moved, reply])
        #expect(groups.map { $0.map(\.id) } == [["a1", "n2", "a2"]])
    }

    @Test("its clock starts at the report that woke the agent, not at the prompt before it")
    func clock() {
        func start(_ messages: [ChatMessage]) -> Date? {
            StatusFacts.turnStart(
                in: ConversationState(
                    messages: messages, status: .running, connection: .live, hasLoadedTranscript: true))
        }
        #expect(start([asked, answer, report]) == report.createdAt)
        #expect(start([asked, answer, report, reply]) == report.createdAt)
        #expect(start([asked]) == asked.createdAt)
    }
}

@Suite("opencode's note that work ended stays inside the turn that is still running")
struct WorkBackOpenCodeTests {
    @Test("the answer after opencode's note is the same turn's answer")
    func sameTurn() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let messages = [
            ChatMessage(id: "u1", role: .user, agentType: .openCode, parts: [MessagePart(id: "p", kind: .text("test it"))], createdAt: at),
            ChatMessage(id: "a1", role: .assistant, agentType: .openCode, parts: [MessagePart(id: "p", kind: .text("Running the tests."))], createdAt: at),
            ChatMessage(
                id: "n1", role: .system, agentType: .openCode,
                parts: [MessagePart(id: "p", kind: .note(TranscriptNote(.workFinished("go test", work: .command, outcome: .completed))))],
                createdAt: at),
            ChatMessage(id: "a2", role: .assistant, agentType: .openCode, parts: [MessagePart(id: "p", kind: .text("All green."))], createdAt: at),
        ]
        #expect(NeuralTurnCache.groups(of: messages).map { $0.map(\.id) } == [["a1", "n1", "a2"]])
    }
}
