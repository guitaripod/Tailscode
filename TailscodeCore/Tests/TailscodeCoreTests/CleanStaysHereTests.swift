import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let reply = CleanFixtures.reply

/// What was promised of a chat this computer only watches. The desk's own tests change the levels and the settings
/// a reading is kept under, so these take their turn among them.
extension CleanDeskTests {
    /// A chat this computer only watches was promised to stay on it: the rules answer at once, nobody is
    /// waited for, and the settings' preview, which a model elsewhere may tidy, is never handed its words.
    @Test func aReplyThatStaysHereIsShownToNoModelElsewhere() async {
        let transport = GistTransport()
        let desk = CleanDesk(
            transport: transport, helper: { GistFixtures.elsewhere }, isReady: { _ in true }, duty: DeviceModelDuty(),
            cache: .disabled)
        CleanChatLevels.set(.telegram, for: "chat-here")
        defer { CleanChatLevels.set(nil, for: "chat-here") }
        let words = reply + "\n\nThis one stays here."
        func shown(_ text: String, sealed: Bool, staysHere: Bool) -> CleanShown {
            CleanTranscript.shown(
                text, key: "stays", chat: "chat-here", surface: .regular, isAnswer: true, sealed: sealed, eligible: true,
                staysHere: staysHere, desk: desk)
        }
        #expect(shown(String(words.prefix(200)), sealed: false, staysHere: true).holding == nil)
        desk.noteLive(key: "stays")
        let settled = shown(words, sealed: true, staysHere: true)
        #expect(!settled.text.isEmpty && settled.holding == nil && settled.bar?.writer == nil)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(transport.asked.isEmpty && desk.cost.asks == 0 && CleanPreviewSource.text != words)
        #expect(shown(words, sealed: true, staysHere: false).holding?.writer == "Pennyroyal")
        await settle(desk) { transport.asked.count == 1 }
        #expect(transport.asked.count == 1, "once a server has the chat it is tidied like any other")
    }

    /// The preview keeps the last long reply it was given, which may be one of a chat this computer only
    /// watches from now on. The words are this test's own, so what a suite beside it offers changes nothing.
    @Test func thePreviewForgetsAReplyFromBeforeItsChatWasWatched() async {
        let words = String(repeating: "I moved the header into its own band above the three columns. ", count: 14)
            + "\n\nI hope this helps! Let me know if you would like anything else. \(UUID().uuidString)"
        let desk = CleanDesk(helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: .disabled)
        CleanChatLevels.set(.telegram, for: "chat-preview")
        defer { CleanChatLevels.set(nil, for: "chat-preview") }
        var isOffered = false
        await settle(desk) {
            _ = CleanTranscript.shown(
                words, key: "preview-source", chat: "chat-preview", surface: .regular, isAnswer: true, sealed: true,
                eligible: false, desk: desk)
            isOffered = CleanPreviewSource.text == words
            return isOffered
        }
        #expect(isOffered)
        desk.keepAllHere()
        #expect(CleanPreviewSource.text != words)
    }

    /// Whose a reply is moves with its chat: a server takes a watched one over, and a chat that was served is
    /// only watched once the server is gone and the folder on show. What was owed before then goes to nobody
    /// elsewhere until it is drawn again.
    @Test func aReplyOwedFromBeforeItsChatWasWatchedGoesToNoModelElsewhere() async {
        let transport = GistTransport()
        let clock = MovingClock()
        let desk = CleanDesk(
            transport: transport, clock: { clock.now }, helper: { GistFixtures.elsewhere },
            isReady: { _ in clock.now.timeIntervalSince(Date()) > 60 }, duty: DeviceModelDuty(), cache: .disabled)
        func look(_ key: String, staysHere: Bool) {
            _ = desk.result(
                key: key, text: reply + key, level: .briefing, recipe: .standard, eligible: true, staysHere: staysHere)
        }
        look("served", staysHere: false)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(transport.asked.isEmpty, "the filed model is out of memory")

        desk.keepAllHere()
        clock.now += NeuralGistPolicy.readinessHolds + 61
        look("watched", staysHere: true)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(transport.asked.isEmpty)
        look("served", staysHere: false)
        await settle(desk) { transport.asked.count == 1 }
        #expect(transport.asked.count == 1, "drawn again in a chat a server has, it is tidied")
    }

    /// A watched reply has only the device's own model to write it, beside others the person's model writes.
    @Test func aReplyThatWaitsForTheDeviceToRestHoldsUpNoOther() async {
        let transport = GistTransport()
        let device = FakeDevice { _ in nil }
        let duty = DeviceModelDuty()
        duty.end(restingUntil: Date().addingTimeInterval(3600))
        let desk = CleanDesk(
            transport: transport, helper: { GistFixtures.elsewhere }, isReady: { _ in true }, duty: duty, cache: .disabled)
        desk.useDevice(device)
        func look(_ key: String, staysHere: Bool) -> Bool {
            desk.result(
                key: key, text: reply + key, level: .briefing, recipe: .standard, eligible: true, staysHere: staysHere
            ).writing
        }
        #expect(look("watched", staysHere: true), "it is still owed")
        #expect(look("served", staysHere: false))
        await settle(desk) { transport.asked.count == 1 }
        #expect(transport.asked.count == 1 && device.asks == 0)
    }

    /// The rows of a settled message are kept under this number. A level some other suite sets moves it too, so the
    /// same reading is taken twice until nothing came between.
    @Test func aReplyIsReadAnewWhenItsChatIsWatchedNoLonger() async {
        let message = ChatMessage(
            id: "m", role: .assistant, agentType: .claudeCode, parts: [MessagePart(id: "p", kind: .text(reply))],
            createdAt: Date())
        func stamp(staysHere: Bool) -> Int {
            CleanReading.of([message], chat: "c", surface: .regular, turnOpen: false, staysHere: staysHere).stamp(of: message)
        }
        #expect(await waitUntil { stamp(staysHere: true) == stamp(staysHere: true) })
        #expect(stamp(staysHere: true) != stamp(staysHere: false))
    }
}
