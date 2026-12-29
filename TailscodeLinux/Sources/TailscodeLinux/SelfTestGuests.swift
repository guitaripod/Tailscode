import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// A chat a second model was brought into reads as who said what: a line with the face over each
    /// turn, none over a chat nobody joined, and one widget that goes from one act into the next
    /// (docs/guests.md).
    static func checkGuests() throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("guests: " + label) }
            claims += 1
        }
        let opus = ChatSpeaker(
            handle: "opus", name: "Opus", model: "claude-opus-5-6", machine: "arch", server: "arch-id", run: "opus#1")
        func message(
            _ id: String, _ role: MessageRole, _ kind: MessagePart.Kind, by speaker: ChatSpeaker? = nil,
            to guests: [ChatSpeaker]? = nil, streaming: Bool = false
        ) -> ChatMessage {
            ChatMessage(
                id: id, role: role, agentType: .claudeCode, parts: [MessagePart(id: id + "-t", kind: kind)],
                createdAt: Date(), isStreaming: streaming, speaker: speaker, addressed: guests)
        }
        func chat(_ last: MessagePart.Kind, streaming: Bool) -> [ChatMessage] {
            [
                message("u1", .user, .text("why does it stall?")), message("a1", .assistant, .text("Memory.")),
                message("u2", .user, .text("@opus do you buy that?"), to: [opus]),
                message("a2", .assistant, .text("No.\n\n@optimus-crime did it ever finish?"), by: opus),
                message(
                    "n1", .system, .note(TranscriptNote(.workFinished("Opus answered", work: .agent, outcome: .completed))),
                    by: opus),
                message("a3", .assistant, last, streaming: streaming),
            ]
        }
        let builder = TranscriptRowBuilder()
        builder.setCatalog([ModelInfo(id: "optimus-crime", name: "Optimus Crime", providerID: "omp")])
        _ = builder.setOwnModel(ModelSelection(providerID: "omp", modelID: "optimus-crime"))
        func voices(_ messages: [ChatMessage]) -> [(key: String, voice: ChatVoice)] {
            builder.rows(for: messages).compactMap { row in
                guard case .voice(let voice) = row.kind else { return nil }
                return (row.key, voice)
            }
        }
        try expect(voices(Array(chat(.text("Yes."), streaming: false).prefix(2))).isEmpty, "a chat of one model has no lines")
        let live = voices(chat(.reasoning("hm"), streaming: true))
        try expect(live.map(\.voice.name) == ["Opus", "Optimus Crime"], "each turn says whose it is: \(live.map(\.voice.name))")
        try expect(live[1].voice.answers?.name == "Opus" && live[1].voice.act == .thinking, "whom it answers and what it does")
        let settled = voices(chat(.text("Yes."), streaming: false))
        try expect(settled[1].key == live[1].key && settled[1].voice.act == .said, "the same row once it has spoken")

        let context = TranscriptContext()
        let widget = ChatVoiceRow.make(live[1].voice, context: context)
        g_object_ref_sink(ptr(widget))
        defer { g_object_unref(ptr(widget)) }
        guard let row = ChatVoiceRow.current(of: widget) else { throw SelfTestFailure("guests: the widget knows its row") }
        try expect(row.reading == "Optimus Crime|to Opus|thinking|true", "a light runs to the one it answers: \(row.reading)")
        row.restate(settled[1].voice, context: context)
        try expect(row.reading == "Optimus Crime|to Opus|said|false", "and rests once it has: \(row.reading)")
        return claims
    }
}
