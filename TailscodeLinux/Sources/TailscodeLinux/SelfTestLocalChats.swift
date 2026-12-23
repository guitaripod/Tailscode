import AgentTestSupport
import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Synchronization
import TailscodeCore

extension SelfTest {
    private static let isServerHere = Mutex(false)
    private static let answer = "Keep them, and rewrite the cookie."
    private static let leftBehind = "Say that search finds attachments too."
    private static let news = "And 0.58 s warm, as in https://example.com/warm and https://example.com/warm.png"

    /// This computer's chats' stage of the full run: says what held, or what did not, and answers how many
    /// stages failed.
    static func reportLocalChats() -> Int {
        do {
            let checks = try checkLocalChats()
            report("local chats: \(checks) claims hold — offered, listed, read, and an answer that waited for a server and went out once")
            return 0
        } catch {
            report("local chats: \(error)")
            return 1
        }
    }

    /// From a computer that has chats and no server to an answer that went out by itself, in a real window and by
    /// key: the chats are offered, one press lists them, what it takes to answer stands over the box with the words
    /// left in it, and the same chat sends them once the server is there. An answer left waiting in a chat the pane
    /// has moved on from goes out as well.
    ///
    /// The chats are invented and in a folder of the check's own, the check itself says when a server is here, and a
    /// stand-in answers for it, so no server of the person's is asked for anything and nothing of theirs is read.
    static func checkLocalChats() throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: @autoclosure () -> String) throws {
            guard condition else { throw SelfTestFailure("local chats: \(label())") }
            claims += 1
        }
        guard gtk_init_check() != 0 else { return 0 }
        adw_init()
        Gtk.installStyle()
        tailscode_set_animations_enabled(0)
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-local-chats-\(getpid())", isDirectory: true)
        let before = (
            folder: getenv("CLAUDE_CONFIG_DIR").map { String(cString: $0) }, vim: Preferences.vimComposer,
            trial: LinuxLocalChats.trial, listed: SessionListCache.load(), last: Preferences.lastSession,
            isDemo: DemoMode.isActive
        )
        DemoMode.leave()
        setenv("CLAUDE_CONFIG_DIR", home.path, 1)
        defer {
            if let folder = before.folder { setenv("CLAUDE_CONFIG_DIR", folder, 1) } else { unsetenv("CLAUDE_CONFIG_DIR") }
            Preferences.setVimComposer(before.vim)
            Preferences.setLastSession(before.last)
            SessionListCache.save(before.listed)
            LinuxLocalChats.trial = before.trial
            if before.isDemo { DemoMode.enterForThisLaunch() } else { DemoMode.leave() }
            LocalAnswerDesk.shared.rehearse(isServerHere: nil)
            try? runBlocking { await ServerDirectory.shared.rehearse(with: nil) }
            try? FileManager.default.removeItem(at: home)
            tailscode_set_animations_enabled(1)
        }
        try LocalChatsFixture.write(into: LocalChatsFolder.usual())
        Preferences.setVimComposer(false)
        isServerHere.withLock { $0 = false }
        let server = try runBlocking { try await standInForAServer() }
        LinuxLocalChats.trial = .ownFolder(nil)
        LocalAnswerDesk.shared.rehearse { isServerHere.withLock { $0 } }
        try runBlocking { await ServerDirectory.shared.rehearse(with: server) }
        try walkLocalChats(server, expect)
        return claims
    }

    /// The folder's chats as a server would list them, which takes whatever is sent and says nothing back.
    private static func standInForAServer() async throws -> MockBackend {
        let folder = LocalChats.makeBackend(reading: LocalChatsFolder.usual(), readsNamedFiles: false)
        let sessions = try await folder.listSessions()
        var scripts: [String: [MockScriptStep]] = [:]
        for session in sessions {
            scripts[session.id] = try await folder.messages(for: session.id).map {
                MockScriptStep(.messageUpserted($0, replaceParts: true), delay: .zero)
            }
        }
        return MockBackend(agentType: .claudeCode, scripts: scripts, interactive: true, sessions: sessions)
    }

    private static func walkLocalChats(
        _ server: MockBackend, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        let host = MainWindow()
        let known = mainWindow
        mainWindow = host
        let tile = TileHost(host: host)
        host.installTiling(tile)
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 1200, 800)
        let root = gtk_overlay_new()!
        let across = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        let list = host.makeSidebarPane()
        gtk_widget_set_size_request(list, 340, -1)
        gtk_widget_set_hexpand(tile.container, 1)
        for part in [list, tile.container] { gtk_box_append(ptr(across), part) }
        gtk_overlay_set_child(op(root), across)
        gtk_window_set_child(ptr(window), root)
        host.window = window
        host.installKeymap(on: window)
        host.installKeyLayer(in: root)
        host.installSidebarLifecycle(on: window)
        host.startLocalChats()
        gtk_window_present(ptr(window))
        defer {
            Seatbelts.shared.onDecision = nil
            host.window = nil
            gtk_window_destroy(ptr(window))
            LocalAnswerDesk.shared.window = known
            mainWindow = known
        }
        let hand = KeyHand(on: window)
        try theDemoLeavesNothing(host, expect)
        try theChatsAreOffered(host, hand, expect)
        try theFolderIsFoundElsewhere(host, expect)
        try aNewChatIsMetByTheCard(host, expect)
        try anAnswerIsLeftWaiting(host, hand, expect)
        try whatIsPressedWaits(host, hand, server, expect)
        try theWaitingAnswerGoesOut(host, hand, server, expect)
        try aPaneGoesOnTooSoon(host, server, expect)
    }

    /// Presses what reads these words by its letters, wherever the keyboard is. What was only just drawn has
    /// a moment to come to its place on the screen.
    private static func choose(_ words: String, _ hand: KeyHand) throws {
        var lettered: [Substring] = []
        for _ in 0..<12 {
            hand.press("<C-S-s>")
            if let letters = KeyLayer.shared.readout.first(where: { $0.words.hasPrefix(words) })?.label {
                hand.press(letters)
                return
            }
            lettered = KeyLayer.shared.readout.map { $0.words.prefix(30) }
            hand.press("<Esc>")
            _ = brainPump(0.25)
        }
        throw SelfTestFailure("local chats: no letters on “\(words)”, only on \(lettered)")
    }

    /// Clicks the button that reads these words, which leaves the keyboard on it.
    private static func click(_ words: String, in part: UnsafeMutablePointer<GtkWidget>?) throws {
        func button(in widget: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
            if Tip.typeName(widget) == "GtkButton", Tip.visibleWords(in: widget) == words { return widget }
            var child = gtk_widget_get_first_child(widget)
            while let current = child {
                if let found = button(in: current) { return found }
                child = gtk_widget_get_next_sibling(current)
            }
            return nil
        }
        guard let found = part.flatMap(button), gtk_widget_grab_focus(found) != 0 else {
            throw SelfTestFailure("local chats: there is no “\(words)” to press")
        }
        tailscode_key_press(found, TAILSCODE_KEY_PRESS, nil)
        _ = brainPump(0.05)
    }

    private static func offers(_ host: MainWindow) -> Bool { offers(host.activePane) }

    private static func offers(_ pane: ChatPane) -> Bool { pane.shownWelcome?.step.fix?.intent == .showLocalChats }

    /// A pane with nothing in it, left standing beside the chat in front. It says what answering takes as the look
    /// finds it, though nobody comes back to it.
    private static func anEmptyPaneBeside(
        _ host: MainWindow, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws -> ChatPane {
        let front = host.activePane
        host.splitHost.splitActive(axis: .horizontal)
        let beside = host.activePane
        try expect(beside !== front, "there is room for a pane beside the chat")
        beside.reset(placeholder: "")
        host.refreshWelcome()
        host.splitHost.focus(front, grabKeyboard: true)
        try expect(
            brainPump(4, until: { beside.shownWelcome?.step.answer?.command != nil }) && host.activePane === front,
            "a pane with nothing in it says what answering takes, though another is in front: \(beside.shownWelcome?.step.title ?? "nothing")")
        return beside
    }

    /// A demo ends in Settings, with a server or with the launch. However it does, the chat it left in the pane,
    /// what was still watched of it and its place in the listing the next launch begins with are gone.
    private static func theDemoLeavesNothing(
        _ host: MainWindow, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        DemoMode.enterForThisLaunch()
        try runBlocking { [weak host] in await host?.refresh() }
        try expect(
            brainPump(6, until: { host.activePane.entry?.profileID.hasPrefix(DemoWorld.profilePrefix) == true }),
            "the demo opens a chat of its own: \(host.activePane.sessionID ?? "none")")
        SavedChatStore.save(host.entries[0])
        SessionListCache.flushEnqueuedSave()
        try expect(!SessionListCache.load().isEmpty, "and its chats are kept for the next launch")
        DemoMode.leave()
        try runBlocking { [weak host] in await host?.refresh() }
        try expect(
            brainPump(6, until: { host.activePane.sessionID == nil && host.entries.isEmpty && offers(host) }),
            "it leaves the pane with the demo, and this computer's own are offered: \(host.activePane.sessionID ?? "none")")
        SessionListCache.flushEnqueuedSave()
        try expect(
            host.watchLeases.isEmpty && SessionListCache.load().isEmpty
                && !SavedChatStore.all().contains { $0.profileID.hasPrefix(DemoWorld.profilePrefix) },
            "and nothing of it is watched, listed or saved")
    }

    private static func theChatsAreOffered(
        _ host: MainWindow, _ hand: KeyHand, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        func isOpen(_ id: String) -> Bool { host.activePane.sessionID == id }
        try runBlocking { [weak host] in await host?.refresh() }
        try expect(brainPump(6, until: { offers(host) }), "a computer with chats of its own offers them")
        try expect(
            brainPump(3, until: { host.activePane.shownWelcome?.step.detail.contains("3") == true }), "and says how many")
        for byLetters in [false, true] {
            if byLetters {
                try choose(LinuxLocalChats.reading.showHelp, hand)
            } else {
                try click(LinuxLocalChats.reading.show, in: host.activePane.transcriptBox)
            }
            try expect(
                brainPump(6, until: { host.entries.count == 3 && isOpen(LocalChatsFixture.finished) }),
                "one press lists them and opens the newest: \(host.entries.count) \(host.activePane.sessionID ?? "none")")
            try expect(
                brainPump(3, until: { host.activePane.editor.hasKeyboard }), "and its box has the keyboard: \(focused(hand))")
            guard !byLetters else { break }
            let beside = try anEmptyPaneBeside(host, expect)
            host.stopLocalChats()
            try expect(
                brainPump(6, until: { host.entries.isEmpty && host.activePane.sessionID == nil && offers(host) }),
                "put away, none of them stays and they are offered again")
            try expect(offers(beside), "in the pane beside it too, where nobody has been: \(beside.shownWelcome?.title ?? "none")")
            host.splitHost.collapse(to: host.activePane)
            try expect(
                host.activePane.bandReveal.map { gtk_revealer_get_reveal_child(op($0)) } == 0,
                "with nothing said of the chat that was open")
        }
        guard case .chat(let first)? = host.visible.first else { throw SelfTestFailure("local chats: no chat is listed first") }
        try expect(first.entry.session.id == LocalChatsFixture.asking, "the chat that asks stands first: \(first.entry.session.title)")
        try openChat(LocalChatsFixture.asking, host)
        try expect(brainPump(6, until: { showsQuestion(host) }), "and shows its question")
        _ = brainPump(0.4)
        let finding = KeyAudit.look(at: hand.window)
        try expect(finding.misses.isEmpty, "a pointer presses what no letter does: \(finding.misses.prefix(3))")
    }

    /// A folder that was moved cannot be read. Chosen where it is now it holds the same chats: the one that
    /// was open stays open, and what its agent says there arrives.
    private static func theFolderIsFoundElsewhere(
        _ host: MainWindow, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        guard let before = LinuxLocalChats.current else { throw SelfTestFailure("local chats: nothing is on show") }
        try openChat(LocalChatsFixture.finished, host)
        let folder = URL(fileURLWithPath: before.path, isDirectory: true)
        let moved = folder.deletingLastPathComponent().appendingPathComponent("elsewhere/projects", isDirectory: true)
        try FileManager.default.createDirectory(
            at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: folder, to: moved)
        try runBlocking { [weak host] in await host?.refresh() }
        try expect(brainPump(4, until: { host.hasLostLocalChats }), "a folder that was moved cannot be read")
        LinuxLocalChats.keep(LocalChats(id: before.id, path: moved.path))
        host.localChatsCameOnShow(after: before)
        try expect(
            brainPump(6, until: { !host.hasLostLocalChats && host.entries.count == 3 }),
            "chosen where it is now, its chats are listed: \(host.entries.count)")
        try LocalChatsFixture.say(news, in: LocalChatsFixture.finished, of: moved)
        func said() -> String { host.activePane.lastState?.messages.last?.text ?? "" }
        try expect(
            brainPump(8, until: { host.activePane.sessionID == LocalChatsFixture.finished && said().hasSuffix(news) }),
            "and the chat that was open reads on there: \(said())")
        try itsAddressesStayLinks(host.activePane, expect)
        try openChat(LocalChatsFixture.asking, host)
        try expect(brainPump(6, until: { showsQuestion(host) }), "the chat that asks shows its question there")
    }

    /// A page that is asked for learns who reads about it, so nobody is asked until a server has the chat.
    private static func itsAddressesStayLinks(
        _ pane: ChatPane, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        func fromTheWeb(_ rows: [TranscriptRow]) -> [TranscriptRow] {
            rows.filter { row in
                switch row.kind {
                case .linkRail, .pictures, .file: return true
                default: return false
                }
            }
        }
        try expect(
            brainPump(3, until: { pane.renderedRows.contains { $0.searchText.hasSuffix(news) } }),
            "what it said is on the screen")
        try expect(fromTheWeb(pane.renderedRows).isEmpty, "with no card and no picture fetched for what it names")
        let builder = TranscriptRowBuilder()
        let drawn = [true, false, true].map { staysHere in
            builder.setCleanChat(LocalChatsFixture.finished, staysHere: staysHere)
            return fromTheWeb(builder.rows(for: pane.lastState?.messages ?? [])).count
        }
        try expect(drawn == [0, 2, 0], "which a chat a server has gets: \(drawn)")
    }

    /// The sheet comes up saying one line and grows with what the look finds.
    private static func aNewChatIsMetByTheCard(
        _ host: MainWindow, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        host.presentNewChat()
        try expect(
            brainPump(4, until: { LocalAnswerSheet.inSight?.command != nil }),
            "a new chat is met by the card, all of it in sight: \(LocalAnswerSheet.inSight?.title ?? "it is not")")
        LocalAnswerSheet.close()
        if let window = host.window { gtk_window_present(ptr(window)) }
        try expect(
            brainPump(3, until: { !LocalAnswerSheet.isOpen && host.activePane.editor.hasKeyboard }),
            "and put away, the box has the keyboard again")
    }

    private static func openChat(_ id: String, _ host: MainWindow) throws {
        let row = host.visible.first { row in
            if case .chat(let chat) = row { return chat.entry.session.id == id }
            return false
        }
        guard let row else { throw SelfTestFailure("local chats: \(id) is not in the list") }
        host.openItem(row)
        guard brainPump(6, until: { host.activePane.sessionID == id && host.activePane.editor.hasKeyboard }) else {
            throw SelfTestFailure("local chats: its row does not open \(id), or leaves the keyboard elsewhere")
        }
    }

    private static func showsQuestion(_ host: MainWindow) -> Bool {
        gtk_widget_get_first_child(host.activePane.pendingBox) != nil
    }

    private static func card(_ host: MainWindow) -> LocalAnswerCard? {
        host.activePane.answerSlot.flatMap { $0.isShown ? $0.card.shown : nil }
    }

    /// The card stays with its chat: the one the pane goes on to has neither it nor the words.
    private static func anAnswerIsLeftWaiting(
        _ host: MainWindow, _ hand: KeyHand, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        let pane = host.activePane
        try openChat(LocalChatsFixture.older, host)
        hand.press("\(leftBehind)<CR>")
        try expect(
            brainPump(4, until: { card(host)?.command != nil && pane.composerText() == leftBehind }),
            "an answer waits in a chat of another project: \(pane.composerText())")
        try openChat(LocalChatsFixture.asking, host)
        try expect(
            brainPump(4, until: { card(host) == nil && pane.composerText().isEmpty }),
            "the next chat has neither its card nor its words: \(pane.composerText())")
        try openChat(LocalChatsFixture.older, host)
        try expect(
            brainPump(4, until: { card(host)?.foot == Localized.text("Your answer is kept and goes out by itself.") }),
            "back in its own chat it still waits: \(card(host)?.foot ?? "no card")")
        try expect(!showsQuestion(host), "under no question of another chat's")
        try openChat(LocalChatsFixture.asking, host)
        try expect(brainPump(6, until: { showsQuestion(host) }), "and the chat that asks shows its question again")
    }

    /// A picked answer and a typed one each say what they wait for, and neither goes out.
    private static func whatIsPressedWaits(
        _ host: MainWindow, _ hand: KeyHand, _ server: MockBackend,
        _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        let pane = host.activePane
        try choose(LocalChatsFixture.choices[0], hand)
        try expect(
            brainPump(4, until: { card(host)?.foot?.contains("“\(LocalChatsFixture.choices[0])”") == true }),
            "a picked answer is kept, and quoted: \(card(host)?.foot ?? "no card")")
        try expect(card(host)?.command?.contains("BRIDGE_PASSWORD=") == true, "with the line that installs a server")
        let finding = KeyAudit.look(at: hand.window)
        try expect(finding.misses.isEmpty, "a pointer presses what no letter does: \(finding.misses.prefix(3))")
        try click("✕", in: pane.answerSlot?.card.widget)
        try expect(
            brainPump(3, until: { card(host) == nil && pane.editor.hasKeyboard }), "put away, the box has the keyboard: \(focused(hand))")
        hand.press("\(answer)<CR>")
        try expect(
            brainPump(4, until: { card(host)?.command != nil && pane.composerText() == answer }),
            "typed words stay in the box under it: \(pane.composerText())")
        try expect(server.recordedPrompts.isEmpty && LinuxLocalChats.current != nil, "and nothing went out")
        try click(Localized.text("Copy"), in: pane.answerSlot?.card.widget)
        try expect(
            brainPump(3, until: { card(host)?.isWaiting == true }), "Copy has the card wait: \(card(host)?.foot ?? "no card")")
        try expect(focused(hand).contains("“\(Localized.text("Copy"))”"), "with the keyboard still on it: \(focused(hand))")
        let copied = Mutex<String?>(nil)
        Gtk.readClipboardText { text in copied.withLock { $0 = text } }
        try expect(
            brainPump(3, until: { copied.withLock { $0 } != nil }) && copied.withLock { $0 } == card(host)?.command,
            "and the line on the clipboard")
    }

    private static func theWaitingAnswerGoesOut(
        _ host: MainWindow, _ hand: KeyHand, _ server: MockBackend,
        _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        let pane = host.activePane
        let watched = LinuxLocalChats.current?.id
        func sent() -> [String] { server.recordedPrompts.map(\.text).sorted() }
        isServerHere.withLock { $0 = true }
        try expect(
            brainPump(6, until: { sent() == [answer, leftBehind] }),
            "both answers go out once a server is here, one of them to a chat no pane shows: \(sent())")
        try expect(
            pane.sessionID == LocalChatsFixture.asking && pane.entry?.profileID == watched,
            "in the chat it was typed in, on the same machine")
        try expect(
            brainPump(4, until: { pane.composerText().isEmpty && card(host) == nil && LinuxLocalChats.current == nil }),
            "the box is empty, the card gone and the folder put away: \(pane.composerText())")
        try expect(
            brainPump(6, until: { host.entries.count == 3 && !host.watchesOnly(watched ?? "") }),
            "and the list is the server's: \(host.entries.count)")
        pane.focusComposer()
        _ = brainPump(0.2)
        hand.press("Thank you.<CR>")
        try expect(
            brainPump(4, until: { sent() == [answer, leftBehind, "Thank you."] }),
            "the next one goes out on its own press: \(sent())")
        try openChat(LocalChatsFixture.older, host)
        _ = brainPump(1.2)
        try expect(pane.composerText().isEmpty, "the box it was left in is empty: \(pane.composerText())")
        try expect(sent().count == 3, "and none of them went twice: \(sent())")
    }

    /// The moment between a server's coming and its conversation, held open: what waits for that is done another
    /// way where the pane goes on to another chat or is hidden behind one, and a pane shown again sends again.
    private static func aPaneGoesOnTooSoon(
        _ host: MainWindow, _ server: MockBackend, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        let pane = host.activePane
        guard let chat = pane.liveKey, let profile = host.knownProfiles.first(where: { $0.id == chat.profileID }) else {
            throw SelfTestFailure("local chats: no chat is open")
        }
        let went = Mutex<[String]>([])
        func takeOver() {
            pane.takeServer(profile, backend: server)
            pane.onceServed {
                went.withLock { $0.append("here") }
            } or: {
                went.withLock { $0.append("alone") }
            }
        }
        func ways() -> [String] { went.withLock { $0 } }
        takeOver()
        try expect(brainPump(4, until: { ways() == ["here"] }), "a pane that stays has it done there: \(ways())")
        takeOver()
        try openChat(LocalChatsFixture.asking, host)
        try expect(ways() == ["here", "alone"], "one that goes on to another chat has it done without it: \(ways())")
        try openChat(LocalChatsFixture.older, host)
        try expect(brainPump(4, until: { pane.conversation != nil }), "the chat opened again has its conversation")
        pane.park()
        try expect(
            brainPump(9, until: { !host.live.hub.keys.contains(chat) }), "a pane behind another lets go of the conversation")
        takeOver()
        try expect(
            brainPump(4, until: { ways() == ["here", "alone", "alone"] }), "and has it done without it: \(ways())")
        pane.unpark()
        try expect(brainPump(4, until: { pane.conversation != nil }), "and shown again it has one to send through")
    }
}
