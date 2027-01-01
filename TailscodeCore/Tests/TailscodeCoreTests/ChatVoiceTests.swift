import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// Who speaks in a conversation a second model was brought into (docs/guests.md).
@Suite struct ChatVoiceTests {
    private let catalog = [ModelInfo(id: "optimus-crime", name: "Optimus Crime", providerID: "omp")]
    private let opus = ChatSpeaker(
        handle: "opus", name: "Opus", model: "claude-opus-5-6", machine: "arch", server: "arch-id", run: "opus#1")

    private func asked(_ id: String, to guests: [ChatSpeaker]? = nil) -> ChatMessage {
        ChatMessage(
            id: id, role: .user, agentType: .claudeCode, parts: [MessagePart(id: id + "-t", kind: .text("q"))],
            createdAt: Date(), addressed: guests)
    }

    private func said(
        _ id: String, by guest: ChatSpeaker? = nil, _ parts: [MessagePart.Kind] = [.text("words")], streaming: Bool = false
    ) -> ChatMessage {
        ChatMessage(
            id: id, role: .assistant, agentType: .claudeCode,
            parts: parts.enumerated().map { MessagePart(id: "\(id)-\($0.offset)", kind: $0.element) }, createdAt: Date(),
            isStreaming: streaming, providerID: guest == nil ? "omp" : nil, modelID: guest?.model ?? "optimus-crime",
            speaker: guest)
    }

    private func passed(_ id: String, from guest: ChatSpeaker) -> ChatMessage {
        ChatMessage(
            id: id, role: .system, agentType: .claudeCode,
            parts: [MessagePart(
                id: id + "/note",
                kind: .note(TranscriptNote(.workFinished("Opus answered", work: .agent, outcome: .completed))))],
            createdAt: Date(), speaker: guest)
    }

    private func tool(_ name: String, _ status: ToolStatus = .completed) -> MessagePart.Kind {
        .tool(ToolCall(id: UUID().uuidString, name: name, status: status))
    }

    @Test func aChatNobodyWasBroughtIntoHasNoLines() {
        var tracker = ChatVoiceTracker()
        #expect(tracker.update([asked("u1"), said("a1"), asked("u2"), said("a2")], catalog: catalog).isEmpty)
        #expect(tracker.guests.isEmpty)
    }

    @Test func aGuestWearsItsNameAndTheChatsOwnModelOnlyWhereItFollowsOne() {
        var tracker = ChatVoiceTracker()
        let chat = [
            asked("u1"), said("a1"), asked("u2", to: [opus]), said("a2", by: opus), said("a3", by: opus),
            asked("u3", to: [opus]), said("a4", by: opus), asked("u4"), said("a5"), asked("u5"), said("a6"),
        ]
        let voices = tracker.update(chat, catalog: catalog)
        #expect(Set(voices.keys) == ["a2", "a4", "a5"])
        #expect(voices["a2"]?.name == "Opus")
        #expect(voices["a5"]?.name == "Optimus Crime")
        #expect(voices.values.allSatisfy { $0.answers == nil })
        #expect(tracker.guests.map(\.name) == ["Opus"])
    }

    @Test func anAnswerThatNamesNoModelIsTheChatsOwnAndTakesItsNameOnceTheCatalogIsHere() {
        var tracker = ChatVoiceTracker()
        var plain = said("a2")
        plain.modelID = nil
        plain.providerID = nil
        let chat = [asked("u1", to: [opus]), said("a1", by: opus), asked("u2"), plain, asked("u3")]
        let own = ModelSelection(providerID: "omp", modelID: "optimus-crime")
        #expect(tracker.update(chat, catalog: [], own: own)["a2"]?.name != "Optimus Crime")
        #expect(tracker.update(chat, catalog: catalog, own: own)["a2"]?.name == "Optimus Crime")
        #expect(tracker.update(chat, catalog: catalog, own: own)["a2"]?.party.model == "optimus-crime")
    }

    @Test func modelsThatTalkToEachOtherSayToWhom() {
        var tracker = ChatVoiceTracker()
        let voices = tracker.update(
            [
                asked("u1"), said("a1"), asked("u2", to: [opus]), said("a2", by: opus), passed("n1", from: opus),
                said("a3"), passed("n2", from: opus), said("a4", by: opus),
            ], catalog: catalog)
        #expect(voices["a2"]?.act == .handedOver)
        #expect(voices["a3"]?.answers?.name == "Opus")
        #expect(voices["a3"]?.act == .handedOver)
        #expect(voices["a4"]?.answers?.name == "Optimus Crime")
        #expect(voices["a4"]?.toWords == "to Optimus Crime")
        #expect(voices["a4"]?.act == .said)
    }

    @Test func theMarkSaysWhatTheModelIsDoingAndThenWhatItCameTo() {
        func act(_ parts: [MessagePart.Kind], streaming: Bool = true, waiting: Set<String> = []) -> VoiceAct? {
            var tracker = ChatVoiceTracker()
            return tracker.update(
                [asked("u", to: [opus]), said("a", by: opus, parts, streaming: streaming)], catalog: catalog,
                waiting: waiting)["a"]?.act
        }
        #expect(act([.text("")]) == .thinking)
        #expect(act([.text("Well")]) == .talking)
        #expect(act([.text("Well"), tool("Bash", .running)]) == .running)
        #expect(act([tool("Edit", .running)]) == .writing)
        #expect(act([tool("Grep", .running)]) == .searching)
        #expect(act([tool("Read")]) == .thinking)
        #expect(act([tool("Bash", .running)], waiting: ["opus#1"]) == .waiting)
        #expect(act([tool("Read"), .text("Fine")], streaming: false) == .looked)
        #expect(act([tool("Edit"), tool("Read"), .text("Fine")], streaming: false) == .changed)
        #expect(act([.text("Fine")], streaming: false) == .said)
    }

    @Test func whatIsReadTokenByTokenIsWhatIsReadAtOnce() {
        let chat = [
            asked("u1"), said("a1"), asked("u2", to: [opus]), said("a2", by: opus, [tool("Read"), .text("x")]),
            said("a3", by: opus, [tool("Edit")]), passed("n1", from: opus), said("a4"), asked("u3"), said("a5"),
        ]
        var growing = ChatVoiceTracker()
        for count in 1...chat.count {
            var live = Array(chat.prefix(count))
            live[count - 1].isStreaming = live[count - 1].role == .assistant
            _ = growing.update(live, catalog: catalog)
            var whole = ChatVoiceTracker()
            #expect(growing.update(Array(chat.prefix(count)), catalog: catalog) == whole.update(Array(chat.prefix(count)), catalog: catalog))
        }
    }

    @Test func aGuestIsNoChangeOfModel() {
        var seams = ModelSeamTracker()
        #expect(seams.update([said("a1"), said("a2", by: opus), said("a3")], catalog: catalog).isEmpty)
    }

    @Test func aMessageIsSpokenToTheModelsItOpensWith() {
        func opening(_ words: String) -> [String] { PeerMark.opening(words, handles: ["opus", "qwen-3.6", "neon"]) }
        #expect(opening("@opus why is this broken?") == ["opus"])
        #expect(opening("@opus: why?") == ["opus"])
        #expect(opening("@opus. Why?") == ["opus"])
        #expect(opening("@opus and @qwen-3.6, look") == ["opus", "qwen-3.6"])
        #expect(opening("@opus @neon look") == ["opus", "neon"])
        #expect(opening("Hey @opus, look") == ["opus"])
        #expect(opening("@opus ask @neon") == ["opus"])
        #expect(opening("Build it and have @opus check").isEmpty)
        #expect(opening("mail me@opus").isEmpty)
        #expect(opening("@somebody and @opus").isEmpty)
    }

    @Test func theRosterAndTheLineSayWhoAnswers() {
        let here = PeerChip(name: "Opus", model: "opus", label: "Opus", server: PeerServerRef(id: "mac", name: "mac"))
        var away = here
        away.server = PeerServerRef(id: "arch-id", name: "arch", address: "http://arch:4242")
        var checker = here
        checker.role = .check
        #expect(PeerChip.speaking([here], in: "@opus why?") == [0])
        #expect(PeerChip.speaking([here], in: "have @opus look").isEmpty)
        #expect(PeerChip.speaking([checker], in: "@opus why?").isEmpty)
        #expect(PeerChip.roster([here], speaking: [0]).first?.speaks == true)
        #expect(PeerChip.roster([here]).first?.speaks == nil)
        #expect(PeerLine.lines([here], facts: PeerLineFacts(lead: "Optimus Crime", speaking: [0])).map(\.text)
            == ["❝ Opus answers you here · this message only"])
        #expect(PeerLine.lines([away], facts: PeerLineFacts(lead: "Optimus Crime", speaking: [0])).map(\.text)
            == ["❝ Opus answers you here from arch and changes nothing · this message only"])
    }

    @Test func aGuestNeverBecomesTheChatsModel() {
        let opus = ChatSpeaker(handle: "opus", name: "Opus", model: "claude-opus-5-6", machine: "arch", server: "arch-id")
        func message(_ id: String, _ role: MessageRole, model: String?, tokens: Int, at second: Double) -> ChatMessage {
            ChatMessage(
                id: id, role: role, agentType: .claudeCode, parts: [MessagePart(id: "t", kind: .text("words"))],
                createdAt: Date(timeIntervalSince1970: second), providerID: model == nil ? nil : "omp", modelID: model,
                context: tokens == 0 ? nil : MessageUsage(input: tokens, output: 0))
        }
        var guest = message("g", .assistant, model: "claude-opus-5-6", tokens: 90_000, at: 4)
        guest.speaker = opus
        let chat = [
            message("p1", .user, model: nil, tokens: 0, at: 1), message("a", .assistant, model: "optimus-crime", tokens: 1_200, at: 2),
            message("p2", .user, model: nil, tokens: 0, at: 3), guest,
        ]
        let catalog = [
            ModelInfo(id: "optimus-crime", name: "Optimus Crime", providerID: "omp"),
            ModelInfo(id: "claude-opus-5-6", name: "Opus 5.6", providerID: "anthropic"),
        ]
        #expect(
            ModelFollow.adoption(
                picked: ModelSelection(providerID: "omp", modelID: "optimus-crime"), pickedAt: Date(timeIntervalSince1970: 0),
                messages: chat, catalog: catalog, contextID: "guest-test") == nil)
        let fill = ContextFill.read(messages: chat, catalog: catalog)
        #expect(fill?.model == "optimus-crime")
        #expect(fill?.used == 1_200)
    }

    @Test func whatOneModelAsksAnotherIsNotAskedOfThePerson() {
        let told = CleanDecisions.read(CleanText.blocks("It waits forever.\n\n@optimus-crime did it ever finish on a short clip?"))
        #expect(told.decisions.isEmpty)
        #expect(told.rest.count == 2)
        #expect(!CleanDecisions.read(CleanText.blocks("It waits forever.\n\nShall I fix it?")).decisions.isEmpty)
    }

    @Test func eachModelsWorkIsATurnOfItsOwn() {
        let opus = ChatSpeaker(handle: "opus", name: "Opus", model: "claude-opus", machine: "arch", server: "arch-id")
        func call(_ id: String) -> MessagePart {
            MessagePart(id: id, kind: .tool(ToolCall(id: id, name: "Bash", status: .completed, input: .object([:]), output: "ok")))
        }
        func said(_ id: String, _ speaker: ChatSpeaker?, at second: Double) -> ChatMessage {
            var message = ChatMessage(
                id: id, role: .assistant, agentType: .claudeCode, parts: [call("c" + id)],
                createdAt: Date(timeIntervalSince1970: second))
            message.speaker = speaker
            return message
        }
        var passed = ChatMessage(
            id: "n", role: .system, agentType: .claudeCode,
            parts: [MessagePart(id: "n/note", kind: .note(TranscriptNote(.workFinished("Opus answered", work: .agent, outcome: .completed))))],
            createdAt: Date(timeIntervalSince1970: 3))
        let person = ChatMessage(
            id: "p", role: .user, agentType: .claudeCode, parts: [MessagePart(id: "t", kind: .text("why?"))],
            createdAt: Date(timeIntervalSince1970: 1))
        let own = NeuralTurns.partition(messages: [person, said("a", opus, at: 2), passed, said("b", nil, at: 4)], running: false)
        #expect(own.count == 1, "work that reports back is more of the same turn")
        passed.speaker = opus
        let shared = NeuralTurns.partition(messages: [person, said("a", opus, at: 2), passed, said("b", nil, at: 4)], running: false)
        #expect(shared.map(\.id) == ["a", "b"])
    }

    @Test func aGuestHasACardOnlyWhileItCannotGoOn() {
        func run(_ state: PeerRunState, speaks: Bool?) -> PeerRun {
            PeerRun(
                run: "opus#1", handle: "opus", name: "Opus", role: .work, model: "opus", machine: "arch", server: "arch-id",
                state: state, startedAt: Date(), speaks: speaks)
        }
        #expect(PeerSeat.carded([run(.working, speaks: true), run(.done, speaks: true)]).isEmpty)
        #expect(PeerSeat.carded([run(.waitsForPerson, speaks: true), run(.working, speaks: nil)]).count == 2)
        #expect(PeerSeat.waiting([run(.waitsForPerson, speaks: true)]) == ["opus#1"])
        #expect(PeerSeat.waiting([run(.waitsForPerson, speaks: nil)]).isEmpty)
    }
}
