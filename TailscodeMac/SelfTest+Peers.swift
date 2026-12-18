import AppKit
import CodingAgentKit
import TailscodeCore

/// Model peers through a real pane over the demo swarm (`TAILSCODE_DEMO_SWARM=1`): every run seated
/// at its `peer_start` call with no call drawn twice, the chat header's count and the peers' spend,
/// a chip put in the box and kept as a draft that opens again with its chip in place, and the sent
/// words read back with the roster gone. `TAILSCODE_SELFTEST_SHOTS=<dir>` writes `peers.png`.
extension SelfTest {
    static func checkPeers() async throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("peers: " + label) }
            claims += 1
        }
        try expect(DemoWorld.swarmDemoEnabled, "the demo swarm is on (TAILSCODE_DEMO_SWARM=1)")
        let profile = DemoWorld.claudeProfile
        guard let backend = DemoWorld.backend(for: profile.id) else { throw SelfTestFailure("peers: no demo backend") }
        let sessions = try await backend.listSessions()
        guard let session = sessions.first(where: { $0.id == DemoWorld.swarmSessionID }) else {
            throw SelfTestFailure("peers: the demo swarm chat is not listed")
        }
        let entry = SessionEntry(
            profileID: profile.id, profileName: profile.name, host: "", backendType: profile.backend, session: session)
        let pane = TranscriptViewController()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 1400), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.contentView = pane.view
        let direct = (try? await backend.subagents(for: session.id))?.compactMap(\.peer).count ?? 0
        try expect(direct >= 9, "the demo backend lists the swarm's runs: \(direct)")
        pane.open(entry, backend: backend)
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            try await Task.sleep(for: .milliseconds(200))
            if pane.lastState?.hasLoadedTranscript == true, !pane.agents.isEmpty, !pane.context.peerSeating.byCall.isEmpty {
                break
            }
        }
        let runs = pane.agents.compactMap(\.peer)
        try expect(
            runs.count >= 9,
            "the swarm's runs reached the pane: \(runs.count), loaded \(pane.lastState?.hasLoadedTranscript == true), \(pane.lastState?.messages.count ?? -1) messages, \(pane.renderedRows.count) rows")
        let seated = pane.context.peerSeating.byCall.values.flatMap { $0 }.count + pane.context.peerSeating.unseated.count
        try expect(seated == runs.count, "every run is seated once: \(seated) of \(runs.count)")
        let peerRows = pane.renderedRows.filter { if case .peers = $0.kind { return true } else { return false } }
        try expect(!peerRows.isEmpty, "the cards stand at their peer_start calls")
        let folded = pane.renderedRows.contains { row in
            guard case .tool(let call) = row.kind else { return false }
            return PeerSeat.folds(call)
        }
        try expect(!folded, "a peer_status or peer_answer call is never a row of its own")
        try expect(
            pane.identityLabel.stringValue.contains(PeerReading.header(lead: pane.peerLeadWord, runs: runs) ?? "\u{0}"),
            "the header counts the peers: \(pane.identityLabel.stringValue)")
        try expect(pane.statusBand.peersSpend == PeerReading.peersSpend(runs), "the spend line adds the peers' share")
        SelfTest.picture(MacShot.png(of: pane.view, over: .windowBackgroundColor), named: "peers")

        let composer = pane.composer
        let chip = PeerChip(name: "Astra", model: "codex/gpt-6.3-astra", label: "GPT-6.3 Astra via Codex", server: PeerServerRef(id: profile.id, name: profile.name))
        composer.setEditorText("ask ", caretAtEnd: true)
        composer.promptEditor.insertChip(chip, replacing: NSRange(location: 4, length: 0))
        composer.insertText("to check it")
        try expect(composer.editorChips == [chip], "the chip stands in the box")
        try expect(composer.peerWords == "ask @astra to check it", "the words read the chip as its handle: \(composer.peerWords)")
        let kept = composer.draftText
        composer.setEditorText("", caretAtEnd: true)
        composer.openKept(kept)
        try expect(composer.editorChips == [chip], "a kept draft opens with its chip")
        try expect(composer.peerWords == "ask @astra to check it", "and its words in place: \(composer.peerWords)")
        try expect(!composer.peerLines.shown.isEmpty, "the lines above the box say who leads")
        try expect(composer.peerLines.marked, "the first line wears the beta mark")
        composer.promptEditor.chipTextView.setSelectedRange(NSRange(location: 5, length: 0))
        composer.promptEditor.chipTextView.deleteBackward(nil)
        try expect(composer.selectedChipLocation == 4, "the first Backspace selects the chip")
        composer.promptEditor.chipTextView.deleteBackward(nil)
        try expect(composer.editorChips.isEmpty, "the second takes it")
        composer.setEditorText("", caretAtEnd: true)

        let sent = "Have @astra look\n\n<peers lead=\"Opus\" machine=\"mac\">\n@astra: GPT-6.3 Astra via Codex on arch, role check\n</peers>"
        var rows: [TranscriptRow] = []
        let read = PeerPrompt.read(sent, key: "m1", isFirst: false, into: &rows)
        let marked = PeerPrompt.marked(TranscriptRow.promptRows(read.words, key: "m1", messageID: "m1"), roster: read.roster)
        try expect(read.words == "Have @astra look", "the roster leaves the sent words")
        try expect(PeerPrompt.chips(marked[0]).map(\.handle) == ["astra"], "the sent chip is found again")
        return claims
    }
}
