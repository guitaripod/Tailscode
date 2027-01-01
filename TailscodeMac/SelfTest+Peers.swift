import AppKit
import CodingAgentKit
import CodingAgentKitApple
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
        let seating = pane.context.peerSeating
        let seated = (Array(seating.byCall.values) + Array(seating.beforePrompt.values)).joined().count + seating.unseated.count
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
        claims += try await checkPastPeers(sessions, on: backend, profile: profile)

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
        let editor = composer.promptEditor
        let spoken = DictationInsertion(before: editor.text, after: "").compose(settled: "and say why", heard: "")
        editor.setDictating(true)
        editor.showDictation(spoken, struck: false)
        try expect(composer.peerWords.hasPrefix("ask @astra to check it and say why"), "a take leaves the chip: \(composer.peerWords)")
        editor.restoreDictation("ask \u{FFFC} to check it", selection: NSRange(location: 0, length: 0))
        try expect(composer.peerWords == "ask @astra to check it", "so does throwing it away: \(composer.peerWords)")
        editor.setDictating(true)
        editor.commitDictation(spoken, from: editor.text)
        try expect(composer.editorChips == [chip], "and keeping it")
        composer.setEditorText("", caretAtEnd: true)
        let unsent = PeerMark.handedBack("@astra to check it", peers: PeerChip.roster([chip], speaking: [0]))
        try expect(composer.adoptForEditing(QueuedSend(text: unsent, attachments: [])), "a message that did not go comes back")
        try expect(composer.editorChips == [chip] && composer.peerWords == "@astra to check it", "with its chip: \(composer.peerWords)")
        composer.setEditorText("", caretAtEnd: true)
        composer.openKept(kept)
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

    /// Runs that are over, with the talk moved on since: each is one line in the turn it began in,
    /// whatever tool began it, nothing stands under the newest message, the same rows asked for again
    /// are the same rows, and a line opens to its card. Writes `peers-past.png` and `peers-past-open.png`.
    private static func checkPastPeers(
        _ sessions: [AgentSession], on backend: any CodingAgentBackend, profile: ConnectionProfile
    ) async throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("peers that are over: " + label) }
            claims += 1
        }
        guard let session = sessions.first(where: { $0.id == DemoWorld.swarmPastID }) else {
            throw SelfTestFailure("peers that are over: the chat is not listed")
        }
        let pane = TranscriptViewController()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 900), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = pane.view
        pane.open(
            SessionEntry(
                profileID: profile.id, profileName: profile.name, host: "", backendType: profile.backend, session: session),
            backend: backend)
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, pane.lastState?.hasLoadedTranscript != true || pane.context.peerSeating == .empty {
            try await Task.sleep(for: .milliseconds(150))
        }
        let seating = pane.context.peerSeating
        try expect(seating.byCall["c8start"]?.map(\.run) == ["opus#1", "opus#2"], "two sit at the call that began them")
        try expect(seating.beforePrompt["c8u3"]?.map(\.run) == ["haiku#1"], "the one no call names stays in its turn")
        try expect(seating.unseated.isEmpty, "and none stands under the talk")
        let keys = pane.renderedRows.map(\.key)
        let place = PeerSeating.key(before: "c8u3")
        try expect(keys.filter { $0 == place }.count == 1, "it is drawn once: \(keys)")
        try expect(
            keys.firstIndex(of: place).map { keys[$0 + 1] } == "break:c8u3", "over the rule of the next message: \(keys)")
        if let state = pane.lastState { pane.apply(state: state, rows: pane.lastFullRows) }
        try expect(pane.renderedRows.map(\.key) == keys, "asked again, the rows are the same")
        func cards() -> [PeerCardView] {
            pane.view.layoutSubtreeIfNeeded()
            var found: [PeerCardView] = []
            var left: [NSView] = [pane.view]
            while let view = left.popLast() {
                if let card = view as? PeerCardView { found.append(card) }
                left += view.subviews
            }
            return found
        }
        let lines = cards()
        try expect(lines.count == 3, "three lines are drawn: \(lines.count)")
        try expect(lines.allSatisfy { $0.frame.height <= 30 }, "each one line tall: \(lines.map(\.frame.height))")
        SelfTest.picture(MacShot.png(of: pane.view, over: .windowBackgroundColor), named: "peers-past")
        pane.context.openPeers.insert("opus#1")
        pane.context.peerToggled?("opus#1")
        try expect(cards().contains { $0.run.run == "opus#1" && $0.frame.height > 60 }, "a line opens to its card")
        SelfTest.picture(MacShot.png(of: pane.view, over: .windowBackgroundColor), named: "peers-past-open")
        withExtendedLifetime(window) {}
        return claims
    }

    /// Another chat brought into one, through real panes over the demo (`TAILSCODE_DEMO_LINKS=1`): a
    /// pasted session ID and the `@` list both become the chat's chip, the line over the box says what
    /// may be done with it and wears no beta mark, each question is a card at its `chat_ask` call, and
    /// the chat that was asked shows the question under who asks it. `TAILSCODE_SELFTEST_SHOTS=<dir>`
    /// writes `links-asking.png`, `links-list.png` and `links-asked.png`.
    static func checkChatLinks() async throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("chat links: " + label) }
            claims += 1
        }
        func wait(_ seconds: Double, until done: () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline, !done() { try await Task.sleep(for: .milliseconds(150)) }
        }
        try expect(DemoWorld.linksDemoEnabled, "the demo links are on (TAILSCODE_DEMO_LINKS=1)")
        let stagesDemo = !DemoMode.isActive
        if stagesDemo { DemoMode.enterForThisLaunch() }
        ServerDirectory.shared.reload()
        defer { if stagesDemo { ServerDirectory.shared.leaveDemoMode() } }
        let profile = DemoWorld.claudeProfile
        guard let backend = DemoWorld.backend(for: profile.id) else { throw SelfTestFailure("chat links: no demo backend") }
        let entries = try await backend.listSessions().map {
            SessionEntry(profileID: profile.id, profileName: profile.name, host: "", backendType: profile.backend, session: $0)
        }
        func open(_ id: String) async throws -> (pane: TranscriptViewController, window: NSWindow) {
            guard let entry = entries.first(where: { $0.session.id == id }) else {
                throw SelfTestFailure("chat links: \(id) is not listed")
            }
            let pane = TranscriptViewController()
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 920, height: 1000), styleMask: [.titled], backing: .buffered, defer: true)
            window.contentView = pane.view
            pane.composer.listedChats = { entries }
            pane.open(entry, backend: backend)
            try await wait(20) { pane.lastState?.hasLoadedTranscript == true && !pane.renderedRows.isEmpty }
            return (pane, window)
        }
        let asking = try await open(DemoWorld.linkAskingID)
        try await wait(20) { !asking.pane.context.peerSeating.byCall.isEmpty }
        let runs = asking.pane.context.peerSeating.byCall.values.flatMap { $0 }
        try expect(runs.count == 2 && runs.allSatisfy { $0.chat != nil }, "both questions sit at their calls: \(runs.count)")
        try expect(asking.pane.context.peerSeating.unseated.isEmpty, "and none stands apart")
        if let whole = asking.pane.lastState {
            var early = whole
            early.messages = []
            asking.pane.lastState = early
            _ = asking.pane.seatPeerRuns(asking.pane.agents)
            try expect(asking.pane.context.peerSeating.unseated.count == 2, "told before the words, they stand apart")
            asking.pane.apply(state: whole, rows: asking.pane.lastFullRows)
            let seating = asking.pane.context.peerSeating
            try expect(seating.unseated.isEmpty && seating.byCall.count == 2, "and take their places when the words come")
        }
        let named = asking.pane.renderedRows.flatMap(PeerPrompt.chips).compactMap(\.chip.chat?.sessionID)
        try expect(named.first == DemoWorld.linkAskedID, "the sent words hold the chat's chip: \(named)")
        SelfTest.picture(MacShot.png(of: asking.pane.view, over: .windowBackgroundColor), named: "links-asking")

        let composer = asking.pane.composer
        try expect(composer.leadLinksChats, "the demo server links chats")
        try expect(composer.pasteLinksChat("use \(DemoWorld.linkAskedID), please"), "a pasted ID is taken")
        try expect(composer.editorChips.map { $0.chat?.sessionID } == [DemoWorld.linkAskedID], "as the chat's chip")
        try expect(
            composer.peerWords.hasPrefix("use @film-the-launch-clip, please"), "with the words round it: \(composer.peerWords)")
        try expect(composer.peerLines.shown.first?.kind == .asks && !composer.peerLines.marked, "one line, with no beta mark")
        try expect(!composer.pasteLinksChat("use demo-link-nowhere, please"), "an ID nobody lists goes in as words")
        let kept = composer.draftText
        composer.setEditorText("", caretAtEnd: true)
        composer.openKept(kept)
        try expect(composer.editorChips.first?.chat?.sessionID == DemoWorld.linkAskedID, "a kept draft opens with it")
        composer.setEditorText("@", caretAtEnd: true)
        composer.updateMention()
        try await wait(10) { !composer.mention.answer.chats.isEmpty }
        let offered = composer.mention.answer.chats.map { $0.candidate.chip.chat?.sessionID }
        try expect(!offered.isEmpty, "@ alone offers chats")
        try expect(!offered.contains(DemoWorld.linkAskingID), "and never the chat being written in")
        asking.pane.view.layoutSubtreeIfNeeded()
        SelfTest.picture(MacShot.png(of: asking.pane.view, over: .windowBackgroundColor), named: "links-list")
        composer.dismissMention()
        composer.setEditorText("", caretAtEnd: true)

        let asked = try await open(DemoWorld.linkAskedID)
        let asks = asked.pane.renderedRows.compactMap { row -> PeerTaskHeader? in
            guard case .peerTask(let task) = row.kind else { return nil }
            return task
        }
        try expect(asks.map(\.session) == [DemoWorld.linkAskingID], "the asked chat says which chat asks")
        try expect(asked.pane.renderedRows.contains(where: \.isAsk), "and its words are not drawn as the person's own")
        SelfTest.picture(MacShot.png(of: asked.pane.view, over: .windowBackgroundColor), named: "links-asked")
        withExtendedLifetime((asking.window, asked.window)) {}
        return claims
    }
}
