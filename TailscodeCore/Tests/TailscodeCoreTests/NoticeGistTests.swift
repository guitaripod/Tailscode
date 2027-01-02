import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A notice says what finished work came to")
struct NoticeGistTests {
    private let helper = ImageGenHelper(address: "http://arch:8081", model: "big")
    private let writer = NoticeWriter(address: "http://arch:8081", model: "big")
    private let wire = NoticeWire(
        kind: .done, seconds: 300, tools: 4, text: String(repeating: "Installed, pid 42. ", count: 20), prompt: "the page jumps")

    private func teller(_ gist: String) -> FinishedWorkTeller {
        FinishedWorkTeller { request in
            let isAsk = request.httpMethod == "POST"
            guard isAsk || request.url?.path == "/v1/models" else { return (Data(), 404) }
            let object: [String: Any] =
                isAsk ? ["choices": [["message": ["content": gist]]]] : ["data": [["id": "big"]]]
            return (try JSONSerialization.data(withJSONObject: object), 200)
        }
    }

    @Test func theBannerSaysItAndTheLongLookKeepsTheAnswer() async {
        let told = await NoticeGist.told(wire, title: "Now line", by: writer, teller: teller("The page holds still."))
        let reading = NoticeWords.reading(told)
        #expect(reading.excerpt == "The page holds still." && reading.gist == reading.excerpt)
        #expect(reading.passage.hasPrefix("Installed, pid 42."))
        #expect(told.userInfoValue().flatMap { NoticeWire(userInfo: [NoticeWire.key: $0]) } == told)
    }

    @Test func withoutAModelTheAnswerIsQuotedAsBefore() async {
        #expect(await NoticeGist.told(wire, title: "", by: nil, teller: teller("x")) == wire)
        let plain = NoticeWords.reading(wire)
        #expect(plain.gist.isEmpty && plain.excerpt.hasPrefix("Installed, pid 42."))
    }

    @Test func aFailureIsNeverRetold() async {
        let failed = NoticeWire(kind: .failed, text: String(repeating: "overloaded ", count: 40))
        #expect(await NoticeGist.told(failed, title: "", by: writer, teller: teller("All good.")) == failed)
    }

    @Test func onlyAFiledModelOnTheirOwnNetworkWritesAndOnlyWhileItMay() {
        #expect(NoticeGist.writer(filed: helper, isOn: true, language: "Finnish")?.language == "Finnish")
        #expect(NoticeGist.writer(filed: helper, isOn: false) == nil)
        #expect(NoticeGist.writer(filed: nil, isOn: true) == nil)
        #expect(NoticeGist.writer(filed: ImageGenHelper(address: "https://api.example.com", model: "m"), isOn: true) == nil)
    }

    @Test func aConversationIsReadFromTheLastAsk() {
        func said(_ id: String, _ role: MessageRole, _ texts: [String]) -> ChatMessage {
            ChatMessage(
                id: id, role: role, agentType: .claudeCode,
                parts: texts.map { MessagePart(id: $0, kind: .text($0)) }, createdAt: Date())
        }
        let messages = [
            said("0", .assistant, ["Older answer"]), said("1", .user, ["the page jumps"]),
            said("2", .assistant, ["The strip grows.", "Fixed."]),
        ]
        let work = NoticeGist.work(in: ConversationState(messages: messages, status: .idle, connection: .live, hasLoadedTranscript: true), title: "Now line")
        #expect(work.prompts == ["the page jumps"] && work.notes == ["The strip grows."] && work.answer == "Fixed.")
    }

    @Test func theMissedListSaysWhatTheBannerCameToSay() {
        let entry = MissedActivity(
            identifier: "done:gist", profileID: "p", sessionID: "gist", title: "Now line", body: "Installed.",
            reason: .turnEnded)
        #expect([entry].retelling("done:gist", as: "The page holds still.").first?.body == "The page holds still.")
        #expect([entry].retelling("done:other", as: "x") == [entry])
    }
}
