import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// A model brought into a chat another one runs, through a real pane over the demo
    /// (`TAILSCODE_DEMO_GUESTS=1`): a line over every turn with the face of whoever speaks, the pill
    /// still on the chat's own model, no card for the guest, a press on its line that puts its chip
    /// into the box, and a message to it that it answers itself. `TAILSCODE_SELFTEST_SHOTS=<dir>`
    /// writes `guests.png` and `guests-box.png`.
    static func checkGuests() async throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("guests: " + label) }
            claims += 1
        }
        func wait(_ seconds: Double, until done: () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline, !done() { try await Task.sleep(for: .milliseconds(150)) }
        }
        try expect(DemoWorld.guestsDemoEnabled, "the demo guests are on (TAILSCODE_DEMO_GUESTS=1)")
        let stagesDemo = !DemoMode.isActive
        if stagesDemo { DemoMode.enterForThisLaunch() }
        ServerDirectory.shared.reload()
        defer { if stagesDemo { ServerDirectory.shared.leaveDemoMode() } }
        let profile = DemoWorld.claudeProfile
        guard let backend = DemoWorld.backend(for: profile.id),
            let session = try await backend.listSessions().first(where: { $0.id == DemoWorld.guestsSessionID })
        else { throw SelfTestFailure("guests: the demo chat is not listed") }
        let pane = TranscriptViewController()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 1100), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = pane.view
        pane.open(
            SessionEntry(
                profileID: profile.id, profileName: profile.name, host: "", backendType: profile.backend, session: session),
            backend: backend)
        func voices() -> [ChatVoice] {
            pane.renderedRows.compactMap { row in
                guard case .voice(let voice) = row.kind else { return nil }
                return voice
            }
        }
        try await wait(20) { voices().count == 3 && voices()[1].name == "Optimus Crime" && voices()[2].act == .writing }
        try expect(voices().map(\.name) == ["Opus 4.8", "Optimus Crime", "Opus 4.8"], "each turn says whose it is: \(voices().map(\.name))")
        try expect(voices().map { $0.answers?.name } == [nil, "Opus 4.8", "Optimus Crime"], "and whom it answers")
        try expect(voices().map(\.act) == [.handedOver, .handedOver, .writing], "and what it does: \(voices().map(\.act))")
        try expect(pane.composer.activeSelection?.modelID.hasSuffix("optimus-crime") == true, "the chat stays on its own model")
        let carded = pane.context.peerSeating
        try expect(carded.byCall.isEmpty && carded.unseated.isEmpty, "a guest that goes on has no card")
        pane.view.layoutSubtreeIfNeeded()
        SelfTest.picture(MacShot.png(of: pane.view, over: .windowBackgroundColor), named: "guests")

        let composer = pane.composer
        pane.context.speakTo?(DemoWorld.guestOpus)
        try expect(composer.editorChips.map(\.name) == ["Opus 4.8"], "a press on its line puts its chip into the box")
        composer.insertText("is it fixed?")
        try expect(composer.peerLines.shown.first?.kind == .answers, "the line over the box says who answers")
        pane.view.layoutSubtreeIfNeeded()
        SelfTest.picture(MacShot.png(of: pane.view, over: .windowBackgroundColor), named: "guests-box")
        composer.setEditorText("", caretAtEnd: true)
        return claims
    }
}
