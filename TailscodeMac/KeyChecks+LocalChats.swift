#if DEBUG
    import AgentTestSupport
    import AppKit
    import CodingAgentKit
    import CodingAgentKitApple
    import TailscodeCore

    extension KeyChecks {
        private static var isServerHere = false

        /// From a Mac that has chats and no server to an answer that went out by itself, every press a key: the
        /// chats are offered, one press lists them, what it takes to answer stands over the box with the words
        /// left in it, and the same chat sends them once the server is there. An answer left waiting in a chat the
        /// pane has moved on from goes out as well. It runs in a child of its own, because it leaves the demo and
        /// starts from an app nobody has used.
        ///
        /// The chats are invented, the check itself says when a server is here, and a stand-in answers for it:
        /// the one this Mac may really run is never asked for anything.
        static func chatsWithNoServerAreAnswered(_ main: MainWindowController) async throws -> String {
            guard KeyCheckWorld.hasChatsOfItsOwn else {
                throw SelfTestFailure("it reads only a folder in the run's own home, which CLAUDE_CONFIG_DIR has to name")
            }
            try LocalChatsFixture.write(into: LocalChatsFolder.usual())
            let server = try await standInForAServer()
            ServerDirectory.standIn = server
            LocalAnswerDesk.shared.rehearse { isServerHere }
            UserDefaults.standard.set(false, forKey: "tailscode.vimComposer")
            main.composerPreferencesChanged()
            try await theChatsAreOffered(main)
            try await theFolderIsFoundElsewhere(main)
            try await theyAreReadBeforeAnythingIsInstalled(main)
            try await anAnswerIsLeftWaiting(main)
            try await whatIsPressedWaits(main, server)
            try await theLineIsCopied(main, server)
            return try await theWaitingAnswerGoesOut(main, server)
        }

        private static func open(_ main: MainWindowController) -> String? { main.transcript.currentEntry?.session.id }

        private static func card(_ main: MainWindowController) -> LocalAnswerCard? {
            main.transcript.answerGlass?.isHidden == false ? main.transcript.answerCard.shown : nil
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

        /// Presses what reads these words by its letters, wherever the keyboard is.
        /// - Parameter part: where it is, for words that more than one thing reads.
        private static func choose(_ words: String, in part: NSView? = nil) async throws {
            await press("<c-s-s>")
            try await hold("letters come up") { KeyLayer.shared.isHinting }
            let lettered = KeyLayer.shared.readout
            let letters = lettered.first { mark in
                mark.words.hasPrefix(words) && part.map { mark.target.view?.isDescendant(of: $0) == true } != false
            }?.label
            guard let letters else {
                throw SelfTestFailure("no letters on “\(words)”, only on \(lettered.map { $0.words.prefix(30) })")
            }
            await press(letters)
        }

        private static func stands() -> String { NSApp.keyWindow.flatMap(KeyLayer.shared.walked)?.words ?? "" }

        /// Tab, until it stands on what says these words.
        private static func walk(to words: String) async throws {
            var passed: [String] = []
            for _ in 0..<60 {
                if stands().hasPrefix(words) { return }
                await press("<tab>")
                passed.append(stands())
            }
            throw SelfTestFailure("Tab never comes to “\(words)”, only to \(Set(passed).sorted())")
        }

        private static func theChatsAreOffered(_ main: MainWindowController) async throws {
            main.transcript.resetPane(placeholder: "")
            main.refreshWelcome()
            func offers() -> Bool { main.transcript.shownWelcome?.step.fix?.intent == .showLocalChats }
            try await hold("a Mac with chats of its own offers them, saying how many") {
                offers() && main.transcript.shownWelcome?.step.detail.contains("3") == true
            }
            var id: String?
            for again in [false, true] {
                try await choose(MacLocalChats.reading.show)
                try await hold("one press lists them: \(main.sidebar.allEntries.count)") {
                    main.sidebar.allEntries.count == 3 && !ServerDirectory.shared.isDemoMode
                }
                try await hold("the newest is open: \(open(main) ?? "none")") { open(main) == LocalChatsFixture.finished }
                try await hold("and its box has the keyboard") { main.transcript.composer.editorHasFocus }
                try await hold("shown again, they are the same machine's") { !again || MacLocalChats.current?.id == id }
                id = MacLocalChats.current?.id
                guard !again else { return }
                let beside = try await anEmptyPaneBeside(main)
                main.stopLocalChats()
                try await hold("put away, none of them stays and they are offered again") {
                    main.sidebar.allEntries.isEmpty && open(main) == nil && offers()
                }
                try await hold("in the pane beside it too, where nobody has been: \(beside.shownWelcome?.title ?? "none")") {
                    beside.shownWelcome?.step.fix?.intent == .showLocalChats
                }
                main.splitPanes.collapse(to: main.transcript)
                DemoMode.enterForThisLaunch()
                await main.sidebar.refresh()
                try await hold("the demo opens a chat of its own: \(open(main) ?? "none")") {
                    main.currentEntry?.profileID.hasPrefix(DemoWorld.profilePrefix) == true
                }
                ServerDirectory.shared.leaveDemoMode()
                await main.sidebar.refresh()
                try await hold("which leaves the window with the demo, and this Mac's own are offered again") {
                    main.sidebar.allEntries.isEmpty && open(main) == nil && offers()
                }
            }
        }

        /// A pane with nothing in it, left standing beside the chat in front. It says what answering takes as the
        /// look finds it, though nobody comes back to it.
        private static func anEmptyPaneBeside(_ main: MainWindowController) async throws -> TranscriptViewController {
            let front = main.transcript
            main.splitPanes.splitActive(axis: .horizontal)
            let beside = main.transcript
            guard beside !== front else { throw SelfTestFailure("there is no room for a pane beside the chat") }
            beside.dismissChooser()
            beside.resetPane(placeholder: "")
            main.refreshWelcome()
            main.splitPanes.focus(front, grabKeyboard: true)
            try await hold("a pane with nothing in it says what answering takes, though another is in front", within: 20) {
                main.transcript === front && beside.shownWelcome?.step.answer?.command != nil
            }
            return beside
        }

        /// A folder that was moved cannot be read. Chosen where it is now it holds the same chats: the one that
        /// was open stays open, and what its agent says there arrives.
        private static func theFolderIsFoundElsewhere(_ main: MainWindowController) async throws {
            guard let before = MacLocalChats.current else { throw SelfTestFailure("the chats are not on show") }
            let news = "And 0.58 s warm, as in https://example.com/warm and https://example.com/warm.png"
            let folder = URL(fileURLWithPath: before.path, isDirectory: true)
            let moved = folder.deletingLastPathComponent().appendingPathComponent("elsewhere/projects", isDirectory: true)
            try FileManager.default.createDirectory(
                at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: folder, to: moved)
            await main.sidebar.refresh()
            try await hold("a folder that was moved cannot be read") { ServerDirectory.shared.hasLostLocalChats }
            MacLocalChats.keep(LocalChats(id: before.id, path: moved.path))
            main.localChatsCameOnShow(after: before)
            try await hold("chosen where it is now, its chats are listed: \(main.sidebar.allEntries.count)") {
                !ServerDirectory.shared.hasLostLocalChats && main.sidebar.allEntries.count == 3
            }
            try LocalChatsFixture.say(news, in: LocalChatsFixture.finished, of: moved)
            func said() -> String { main.transcript.lastState?.messages.last?.text ?? "" }
            try await hold("and the chat that was open reads on there: \(said())", within: 8) {
                open(main) == LocalChatsFixture.finished && said().hasSuffix(news)
            }
            try await itsAddressesStayLinks(main.transcript, saying: news)
        }

        /// A page that is asked for learns who reads about it, so nobody is asked until a server has the chat.
        private static func itsAddressesStayLinks(_ pane: TranscriptViewController, saying news: String) async throws {
            func fromTheWeb(_ rows: [TranscriptRow]) -> [TranscriptRow] {
                rows.filter { row in
                    switch row.kind {
                    case .linkRail, .pictures, .file: return true
                    default: return false
                    }
                }
            }
            try await hold("what it said is on the screen, with no card and no picture fetched for what it names") {
                pane.lastFullRows.contains { $0.searchText.hasSuffix(news) } && fromTheWeb(pane.lastFullRows).isEmpty
            }
            let builder = TranscriptRowBuilder()
            let drawn = [true, false, true].map { staysHere in
                builder.staysHere = staysHere
                return fromTheWeb(builder.rows(for: pane.lastState?.messages ?? [])).count
            }
            try await hold("which a chat a server has gets: \(drawn)") { drawn == [0, 2, 0] }
        }

        private static func theyAreReadBeforeAnythingIsInstalled(_ main: MainWindowController) async throws {
            await press("<s-tab><s-tab>")
            try await hold("Shift+Tab goes from the box to the list") { main.sidebar.hasTheKeyboard }
            await press("<up>")
            try await hold("where the chat that asks stands first, one row up") {
                main.sidebar.cursor == 0 && main.sidebar.visible.first?.entries.first?.session.id == LocalChatsFixture.asking
            }
            await press("<cr>")
            try await hold("and Return opens it, with the keyboard in its box: \(open(main) ?? "none")") {
                open(main) == LocalChatsFixture.asking && main.transcript.composer.editorHasFocus
            }
            var seen = (windows: 0, controls: 0)
            try look(main.window ?? NSWindow(), &seen)
        }

        /// From wherever the keyboard is to the list, to the row of this chat and into its box.
        private static func openByKey(_ id: String, _ main: MainWindowController) async throws {
            for _ in 0..<8 where !main.sidebar.hasTheKeyboard { await press("<s-tab>") }
            let rows = main.sidebar.visible.map { $0.entries.first?.session.id }
            guard let row = rows.firstIndex(of: id) else { throw SelfTestFailure("\(id) is not in the list") }
            for _ in rows where main.sidebar.cursor != row { await press(main.sidebar.cursor > row ? "<up>" : "<down>") }
            await press("<cr>")
            try await hold("Return opens the chat the row names, with the keyboard in its box: \(open(main) ?? "none")") {
                open(main) == id && main.transcript.composer.editorHasFocus
            }
        }

        /// The card stays with its chat: the one the pane goes on to has neither it nor the words.
        private static func anAnswerIsLeftWaiting(_ main: MainWindowController) async throws {
            try await openByKey(LocalChatsFixture.older, main)
            await press("\(leftBehind)<cr>")
            try await hold("an answer waits in a chat of another project: \(main.transcript.composer.draftText)") {
                card(main)?.command != nil && main.transcript.composer.draftText == leftBehind
            }
            try await openByKey(LocalChatsFixture.asking, main)
            try await hold("the next chat has neither its card nor its words: \(main.transcript.composer.draftText)") {
                card(main) == nil && main.transcript.composer.draftText.isEmpty
            }
            try await openByKey(LocalChatsFixture.older, main)
            try await hold("back in its own chat it still waits: \(card(main)?.foot ?? "no card")") {
                card(main)?.command != nil && main.transcript.composer.draftText == leftBehind
            }
            try await openByKey(LocalChatsFixture.asking, main)
        }

        /// A new chat, a picked answer and a typed one each say what they wait for, and none of them goes out.
        private static func whatIsPressedWaits(_ main: MainWindowController, _ server: MockBackend) async throws {
            var seen = (windows: 0, controls: 0)
            func line() -> String? { LocalAnswerDesk.shared.card().command }
            await press("<d-n>")
            try await hold("a new chat asks for the server too") {
                LocalAnswerSheet.isOpen && main.window?.attachedSheet != nil && line()?.contains("BRIDGE_PASSWORD=") == true
            }
            if let sheet = main.window?.attachedSheet { try look(sheet, &seen) }
            try await walk(to: Localized.text("Copy"))
            await press("<cr>")
            try await hold("Copy puts the line on the clipboard") { copied() == line() }
            try await hold("and the sheet waits with the keyboard still on Copy: \(stands())") {
                LocalAnswerDesk.shared.card().isWaiting && stands().hasPrefix(Localized.text("Copy"))
            }
            NSPasteboard.general.clearContents()
            await press("<esc>")
            try await hold("and Escape takes it back") { !LocalAnswerSheet.isOpen && main.window?.attachedSheet == nil }

            try await choose(LocalChatsFixture.choices[0])
            try await hold("a picked answer is kept, and quoted: \(card(main)?.foot ?? "no card")") {
                card(main)?.foot?.contains("“\(LocalChatsFixture.choices[0])”") == true
            }
            try look(main.window ?? NSWindow(), &seen)
            try await choose(Localized.text("Close"), in: main.transcript.answerCard)
            try await hold("the card goes away and the box has the keyboard") {
                card(main) == nil && main.transcript.composer.editorHasFocus
            }

            try await aGoalWaitsToo(main)
            await press("\(answer)<cr>")
            try await hold("typed words stay in the box under it: \(main.transcript.composer.draftText)") {
                card(main)?.command != nil && main.transcript.composer.draftText == answer
            }
            try await hold("nothing went out, and nothing says it did") {
                server.recordedPrompts.isEmpty && MacLocalChats.current != nil && open(main) == LocalChatsFixture.asking
            }
        }

        /// A goal is asked for on a sheet of its own, which holds on to what was written until it has gone out.
        private static func aGoalWaitsToo(_ main: MainWindowController) async throws {
            guard let chat = main.transcript.currentEntry else { throw SelfTestFailure("no chat is open") }
            let goal = "the whole suite passes", scope = DraftScope.goal(profileID: chat.profileID, sessionID: chat.session.id)
            main.perform(bandAction: .goal, on: main.transcript)
            try await hold("the goal has a sheet") { main.window?.attachedSheet != nil }
            await press("\(goal)<cr>")
            try await hold("a goal needs the server too: \(card(main)?.foot ?? "no card")") {
                main.window?.attachedSheet == nil && card(main)?.foot?.contains("“/goal \(goal)”") == true
            }
            try await hold("and is not lost meanwhile: \(DraftStore.text(for: scope))") { DraftStore.text(for: scope) == goal }
            try await choose(Localized.text("Close"), in: main.transcript.answerCard)
            try await hold("put away, the box has the keyboard again") {
                card(main) == nil && main.transcript.composer.editorHasFocus
            }
            DraftStore.clear(scope)
        }

        private static let answer = "Keep them, and rewrite the cookie."
        private static let leftBehind = "Say that search finds attachments too."

        private static func copied() -> String? { NSPasteboard.general.string(forType: .string) }

        private static func theLineIsCopied(_ main: MainWindowController, _ server: MockBackend) async throws {
            try await choose(Localized.text("Copy"), in: main.transcript.answerCard)
            try await hold("the card over the box copies the same line") { copied() != nil && copied() == card(main)?.command }
            try await hold("and waits, its answer still to come: \(card(main)?.foot ?? "no card")") {
                card(main)?.isWaiting == true && server.recordedPrompts.isEmpty && main.transcript.composer.editorHasFocus
            }
        }

        private static func theWaitingAnswerGoesOut(_ main: MainWindowController, _ server: MockBackend) async throws -> String {
            guard let watched = MacLocalChats.current?.id else { throw SelfTestFailure("the chats are not on show any more") }
            let since = ContinuousClock.now
            isServerHere = true
            func sent() -> [String] { server.recordedPrompts.map(\.text).sorted() }
            try await hold("both answers go out once a server is here, one of them to a chat no pane shows: \(sent())") {
                sent() == [answer, leftBehind]
            }
            let took = ContinuousClock.now - since
            try await hold("in the chat it was typed in, which is the same chat of the same machine") {
                open(main) == LocalChatsFixture.asking && main.transcript.currentEntry?.profileID == watched
            }
            try await hold("the box is empty, the card gone and the folder put away") {
                main.transcript.composer.draftText.isEmpty && card(main) == nil && MacLocalChats.current == nil
                    && !ServerDirectory.shared.watchesOnly(watched)
            }
            try await hold("which leaves its id to the server for good") { LocalChatsStore.idForNext != watched }
            try await hold("and the list is the server's: \(main.sidebar.allEntries.count)") {
                main.sidebar.allEntries.count == 3 && main.sidebar.allEntries.allSatisfy { $0.profileID == watched }
            }
            for _ in 0..<30 where !main.transcript.composer.editorHasFocus { await press("<tab>") }
            await press("Thank you.<cr>")
            try await hold("the next one goes out on its own press: \(sent())") {
                sent() == [answer, leftBehind, "Thank you."]
            }
            try await openByKey(LocalChatsFixture.older, main)
            try? await Task.sleep(for: .milliseconds(1500))
            try await hold("the box it was left in is empty: \(main.transcript.composer.draftText)") {
                main.transcript.composer.draftText.isEmpty
            }
            guard sent().count == 3 else { throw SelfTestFailure("something was sent again: \(sent())") }
            return ", the waiting answer out \(took.components.attoseconds / 1_000_000_000_000_000 + took.components.seconds * 1000) ms"
                + " after the server was here"
        }
    }
#endif
