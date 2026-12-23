#if DEBUG
    import AppKit
    import CodingAgentKit
    import TailscodeCore

    extension KeyChecks {
        /// Every key here is pressed as a hand would press it, in the chats' window with vim on.
        static func theKeysDoWhatTheySay(_ main: MainWindowController) async throws {
            try await theMenuBarKnowsItsKeys()
            try await theChatsAreWalked(main)
            try await theChatsAreMarked(main)
            try await theListForgetsItsPlaceWhenLeft(main)
            try await aChatsKeysReachWhatIsInHand(main)
            try await theListIsNarrowedAndGivenBack(main)
            try await theCalendarIsWalked(main)
            try await everyKeyIsInTheSheet(main)
            try await aPaneWithoutAChatIsTypedInto(main)
            try await aPageIsTypedInto(main)
            try await aBoardIsPickedFromByKey()
            try await aSequenceSaysWhatComesNext(main)
            try await theMenusComeUp(main)
            try await thingsArePressedByTheirLetters(main)
            try await lettersStayWithTheirChats(main)
            try await lettersReachWhatComesLate(main)
            try await anApprovalKeepsItsLetters(main)
            try await aPopoverHasItsKeysToItself(main)
            try await tabComesToEverythingInAWindow(main)
            try await theColosseumIsWalked(main)
            try await whatCannotCloseStays(main)
            try await wordsAreNotThrownAwayUnasked(main)
            try await aShortcutIsChangedByKeyAlone(main)
            try await theNewestIsAskedFirst()
        }

        private static func open(_ main: MainWindowController) -> String? { main.transcript.entry?.session.id }

        private static func listed(_ number: Int, _ main: MainWindowController) -> String? {
            main.sidebar.visible.indices.contains(number - 1) ? main.sidebar.visible[number - 1].entries.first?.session.id : nil
        }

        /// Letters are commands: nothing is being written, and no box has the keyboard.
        private static func isCommanding(_ main: MainWindowController) -> Bool {
            NSApp.keyWindow === main.window && main.keyContext() == .normal && !main.transcript.composer.editorHasFocus
        }

        /// A window besides the chats' own is up and has the keyboard.
        private static func hasOpenedOne(_ main: MainWindowController) -> Bool {
            NSApp.keyWindow.map { window in others(than: main).contains { $0 === window } } == true
        }

        private static func theMenuBarKnowsItsKeys() async throws {
            func actions(_ menu: NSMenu) -> [Selector] {
                menu.items.flatMap { item in [item.action].compactMap { $0 } + (item.submenu.map(actions) ?? []) }
            }
            let there = Set((NSApp.mainMenu.map(actions) ?? []).map(NSStringFromSelector))
            let missing = MainMenu.shortcuts.filter { !there.contains(NSStringFromSelector($0.1)) }.map(\.0)
            try await hold("the menu bar has no item for \(missing)") { missing.isEmpty }
        }

        private static func order(_ main: MainWindowController) -> [String] {
            main.sidebar.visible.compactMap { $0.entries.first?.session.id }
        }

        /// The chat that stands `steps` below the open one now.
        private static func neighbour(_ steps: Int, _ main: MainWindowController) -> String? {
            let order = order(main)
            guard let at = open(main).flatMap({ order.firstIndex(of: $0) }), order.indices.contains(at + steps) else { return nil }
            return order[at + steps]
        }

        /// Judges what keys do along the list only by a time it stood still. The demo's chats go on working
        /// and any of them can change its place between one key and the next, after which it is tried again.
        private static func whileTheListStands(_ main: MainWindowController, _ work: @MainActor () async throws -> Void) async throws {
            var failure: Error = SelfTestFailure("the list never stood still")
            for _ in 0..<5 {
                let before = order(main)
                do { return try await work() } catch { failure = error }
                if order(main) == before { break }
            }
            throw failure
        }

        private static func goes(
            to chat: @autoclosure () -> String?, by keys: String, _ claim: String, _ main: MainWindowController,
            and truth: @MainActor () -> Bool = { true }
        ) async throws {
            try await whileTheListStands(main) {
                let chat = chat()
                await press(keys)
                try await hold("\(claim): \(open(main) ?? "-") and not \(chat ?? "-")", within: 2) { chat != nil && open(main) == chat && truth() }
            }
        }

        private static func theChatsAreWalked(_ main: MainWindowController) async throws {
            try await hold("a window that opens with vim on takes commands") { isCommanding(main) }
            try await goes(to: listed(2, main), by: "2", "2 opens the second chat", main)
            try await goes(to: listed(2, main), by: "3K", "K from the third the one above it", main)
            try await goes(to: listed(4, main), by: "3J", "and J the one below", main)
            try await hold("with the keys still commands") { isCommanding(main) }
            await press("<tab>")
            try await hold("Tab goes from the conversation to its box") { main.transcript.composer.editorHasFocus }
            await press("<s-tab>")
            try await hold("Shift+Tab back to it") { isCommanding(main) }
            await press("<s-tab>")
            try await hold("and from there to the chats' list") { main.sidebar.hasTheKeyboard }
            try await goes(to: neighbour(1, main), by: "j", "where j goes down them", main) { main.sidebar.hasTheKeyboard }
            await press("<cr>")
            try await hold("and Return goes into the one it is on") { isCommanding(main) && !main.sidebar.hasTheKeyboard }
            try await goes(to: listed(1, main), by: "1", "1 opens the first", main)
        }

        private static func theChatsAreMarked(_ main: MainWindowController) async throws {
            func held() -> Set<String> {
                Set(main.sidebar.visible.flatMap(\.entries).filter(main.sidebar.selection.contains).map(\.session.id))
            }
            func standing() -> String? { main.sidebar.standingRow.flatMap(main.sidebar.listedIndex(ofRow:)).flatMap { listed($0 + 1, main) } }
            try await whileTheListStands(main) {
                await press(main.sidebar.hasTheKeyboard ? "<esc><tab>" : "<esc>")
                let first = open(main)
                await press("<space>")
                try await hold("Space marks the open chat: \(held())", within: 2) { first != nil && held() == [first] }
                await press("J")
                let second = open(main)
                await press("<space>")
                try await hold("and the next, once J has gone there: \(held())", within: 2) { second != first && held() == [first, second] }
                await press("<esc>")
                try await hold("Escape lets go of both: \(held())", within: 2) { held().isEmpty }
                await press("<s-tab><s-down><s-down>")
                try await hold("Shift+Down in the list marks the chats it passes: \(held())", within: 2) {
                    held().count == 3 && main.sidebar.hasTheKeyboard
                }
                await press("<s-up>")
                try await hold("and Shift+Up gives one back: \(held())", within: 2) { held().count == 2 }
                let next = neighbour(2, main)
                await press("<down>")
                try await hold("an arrow goes on from the last one marked: \(standing() ?? "-")", within: 2) { next != nil && standing() == next }
                await press("<space>")
                try await hold("and Space marks the chat it stands on: \(held())", within: 2) { held().count == 3 && held().contains(next ?? "") }
                await press("<esc><tab>")
                try await hold("Escape lets go of them all", within: 2) { held().isEmpty && isCommanding(main) }
            }
        }

        /// Once the keyboard is out of the list, what is done to "the chat" is done to the open one again.
        private static func theListForgetsItsPlaceWhenLeft(_ main: MainWindowController) async throws {
            let list = main.sidebar
            func cursor() -> String? { listed(list.cursor + 1, main) }
            try await whileTheListStands(main) {
                await press(list.hasTheKeyboard ? "<esc>" : "<esc><s-tab>")
                await press("<down><down>")
                try await hold("arrows stand on a chat without opening it: \(cursor() ?? "-")", within: 2) {
                    cursor() != nil && cursor() != open(main) && list.standingRow == list.tableView.selectedRow
                }
                await press("<tab>")
                try await hold("Tab leaves the list, which is back at the open chat: \(cursor() ?? "-")", within: 2) {
                    isCommanding(main) && cursor() == open(main) && list.tableView.selectedRow == open(main).flatMap(list.rowIndex)
                }
            }
        }

        /// A chat's own keys are about every marked chat, and with none marked about the one the list stands
        /// on, which need not be the open one.
        private static func aChatsKeysReachWhatIsInHand(_ main: MainWindowController) async throws {
            let list = main.sidebar
            func entry(_ id: String?) -> SessionEntry? { list.entries.first { $0.session.id == id } }
            func isSaved(_ id: String?) -> Bool { entry(id).map { SavedChatStore.contains($0) } == true }
            func isArchived(_ id: String?) -> Bool {
                entry(id).map { ArchivedChatStore.contains(profileID: $0.profileID, sessionID: $0.session.id) } == true
            }
            try await whileTheListStands(main) {
                await press(list.hasTheKeyboard ? "<esc>" : "<esc><s-tab>")
                await press("<down>")
                let other = list.standingChat?.session.id
                let was = (isSaved(other), isSaved(open(main)))
                await press("b")
                try await hold("b saves the chat the list stands on and not the open one: \(other ?? "-")", within: 2) {
                    other != nil && other != open(main) && isSaved(other) != was.0 && isSaved(open(main)) == was.1
                }
                await press("b")
                try await hold("and lets go of the same one: \(list.standingChat?.session.id ?? "-")", within: 2) {
                    isSaved(other) == was.0 && list.standingChat?.session.id == other
                }
                await press("<tab>")
            }
            try await whileTheListStands(main) {
                if list.showingArchive { await press("E") }
                await press(list.hasTheKeyboard ? "<esc><tab>" : "<esc>")
                let first = open(main)
                await press("<space>J")
                let second = open(main)
                await press("<space>e")
                try await hold("with two chats marked e archives both: \(list.markedCount) still marked", within: 2) {
                    first != second && isArchived(first) && isArchived(second) && list.markedCount == 0
                }
                await press("E<c-a>")
                try await hold("E shows the archive and ctrl+a marks all of it: \(list.markedCount)", within: 2) {
                    list.showingArchive && list.markedCount >= 2
                }
                await press("eE")
                try await hold("where e takes them all out again", within: 2) {
                    !list.showingArchive && !isArchived(first) && !isArchived(second)
                }
            }
        }

        private static func theListIsNarrowedAndGivenBack(_ main: MainWindowController) async throws {
            let whole = main.sidebar.visible.count
            await press("/")
            try await hold("/ goes to the field over the list") { main.keyContext() == .insert && !main.transcript.composer.editorHasFocus }
            await press("jitter")
            try await hold("what is typed narrows it: \(main.sidebar.visible.count) of \(whole)") { main.sidebar.visible.count < whole }
            await press("<esc>")
            try await hold("Escape stops the typing and keeps the words") {
                main.keyContext() == .normal && main.sidebar.searchField.stringValue == "jitter"
            }
            await press("<esc>")
            try await hold("and once more lets go of them: \(main.sidebar.visible.count) of \(whole)") {
                main.sidebar.searchField.stringValue.isEmpty && main.sidebar.visible.count == whole
            }
            await press("/")
            await burst("jitter<cr>")
            try await hold("Return right behind the last letter searches for all of them", within: 20) {
                main.sidebar.searchBoard?.query == "jitter" && !main.sidebar.searchRunning
            }
            await press("<esc><esc>")
            try await hold("and Escape goes back to the list: \(main.sidebar.visible.count) of \(whole)") {
                main.sidebar.searchBoard == nil && main.sidebar.visible.count == whole && main.keyContext() == .normal
            }
        }

        private static func theCalendarIsWalked(_ main: MainWindowController) async throws {
            func day() -> ChatDay? { main.sidebar.calendarFocus?.day }
            await press("C")
            try await hold("C brings the calendar and gives it the keyboard") { day() != nil && main.sidebar.calendarHasTheKeyboard }
            await press("t")
            let today = ChatDay(Date(), calendar: .current)
            try await hold("t stands on today") { day() == today }
            await press("h")
            let yesterday = day()
            try await hold("h on the day before: \(String(describing: day()))") { yesterday.map { $0 < today } == true }
            await press("k")
            try await hold("k a week before that: \(String(describing: day()))") { day().map { $0 < (yesterday ?? today) } == true }
            await press("C")
            try await hold("and C again gives the keyboard back") { main.sidebar.calendarFocus == nil && isCommanding(main) }
        }

        private static func everyKeyIsInTheSheet(_ main: MainWindowController) async throws {
            func sheet() -> (rows: Int, chosen: String?, columns: Int)? {
                (main.cheatsheet as? KeySheetPanel).flatMap { $0.isVisible ? $0.reading : nil }
            }
            await press("?")
            try await hold("? lists every key: \(sheet()?.rows ?? 0)") { (sheet()?.rows ?? 0) > 90 }
            await press("usage")
            try await hold("typing finds one by name: \(sheet()?.chosen ?? "-")") { sheet()?.chosen == "app.usage" }
            await press("<cr>")
            try await hold("and Return does it") { sheet() == nil && hasOpenedOne(main) }
            await press("<esc>")
            try await hold("Escape closes what it opened") { others(than: main).isEmpty && isCommanding(main) }
            await press(":")
            try await hold(": asks for a command") { (sheet()?.rows ?? 0) > 5 }
            await burst("vs<cr>")
            try await hold("by vim's names too, however fast: :vs splits the chat into \(main.splitPanes.paneCount)") {
                sheet() == nil && main.splitPanes.paneCount == 2
            }
            await press("<c-w>c")
            try await hold("and ctrl+w c closes the split") { main.splitPanes.paneCount == 1 && isCommanding(main) }
        }

        /// A pane that holds no chat is typed into like one: the key that writes leads to the words of a Studio and to
        /// whatever a page, a film or a preview asks for, and is the one they wear. Escape leads out again, and Tab goes
        /// on to the next pane from there.
        private static func aPaneWithoutAChatIsTypedInto(_ main: MainWindowController) async throws {
            func write() -> [String] {
                main.window.map { KeyLayer.shared.worn(in: $0).filter { $0.id == "composer.write" }.map(\.cap) } ?? []
            }
            await press(":")
            await burst("vs<cr>")
            try await hold("a second pane opens") { main.splitPanes.paneCount == 2 }
            var slots: [(String, (TranscriptViewController) -> Void)] = [
                ("a Studio", { $0.showDraw(ImageGenEndpoint(host: "127.0.0.1")) }), ("a page", { $0.showWeb(nil) }),
                ("a preview", { $0.showPreview(nil, runs: false) }),
            ]
            #if !TAILSCODE_MAS
                slots.append(("a film", { $0.showVideo(nil) }))
            #endif
            for (name, fill) in slots {
                main.transcript.clearSlot()
                fill(main.transcript)
                await press("<esc>")
                try await hold("\(name) that is not typed in says how to: \(write())") { isCommanding(main) && write() == ["i"] }
                await press("i")
                try await hold("and i writes in \(name)") { !isCommanding(main) && main.window.map(KeyLayer.types) == true }
                await press("<esc>")
            }
            try await whatAPaneAskedForLetsTheKeyboardGo(main, write)
            main.transcript.clearSlot()
            await press("<c-w>c")
            try await hold("and the pane closes as any other") { main.splitPanes.paneCount == 1 && isCommanding(main) }
        }

        /// What was asked for in a pane is given and starts, and the next key is a command again. A film that will
        /// not open asks once more, and the key that writes leads back to what was typed.
        private static func whatAPaneAskedForLetsTheKeyboardGo(_ main: MainWindowController, _ write: () -> [String]) async throws {
            main.transcript.clearSlot()
            main.transcript.showPreview(nil, runs: false)
            await press("<esc>i")
            try await hold("a preview is typed into") { !isCommanding(main) }
            main.transcript.preview?.point(at: PreviewTarget(host: "127.0.0.1", port: 9, project: "Nothing"))
            try await hold("and once it starts the keyboard is with the commands") { isCommanding(main) && write().isEmpty }
            #if !TAILSCODE_MAS
                main.transcript.clearSlot()
                main.transcript.showVideo(nil)
                await press("<esc>i/nowhere/film.mp4<cr>")
                try await hold("so it is once a film is chosen: \(main.transcript.videoSummary ?? "")") {
                    isCommanding(main) && main.transcript.video?.isAsking == false
                }
                try await hold("one that will not open says so: \(main.transcript.videoSummary ?? "")", within: 20) {
                    main.transcript.video?.showsPrompt == true && write() == ["i"]
                }
                await press("i")
                try await hold("and i corrects it") { main.transcript.isTypedIn && !isCommanding(main) }
                await press("<esc>")
            #endif
        }

        private static func aSequenceSaysWhatComesNext(_ main: MainWindowController) async throws {
            await press("g")
            try await hold("g waits, and says for what") { main.keyCard.isUp }
            try await hold("in words that all show whole, unlike \(main.keyCard.cut)") { main.keyCard.cut.isEmpty }
            await press("k")
            try await hold("g k puts the keys on the controls") { KeyLayer.shared.showsCaps && !main.keyCard.isUp }
            guard let window = main.window else { return }
            KeyLayer.shared.look(now: true)
            let caps = KeyLayer.shared.standing(in: window)
            try await hold("each of them somewhere: \(caps.count)") { caps.count > 12 }
            try await hold("and none over words: \(caps.filter { $0.covered > 0.1 }.map(\.worn.cap))") { caps.allSatisfy { $0.covered <= 0.1 } }
            await press("gk")
            try await hold("and takes them off again") { !KeyLayer.shared.showsCaps }
            await press("g")
            try await hold("a g that nothing follows") { main.keyCard.isUp }
            let ground = main.transcript.view
            await click(in: window, at: ground.convert(NSPoint(x: ground.bounds.midX, y: ground.bounds.midY), to: nil))
            try await hold("is forgotten once the pointer presses something") { !main.keyCard.isUp && main.pendingChords.isEmpty }
        }

        /// One key opens the menu of the open chat, and another that of the chat the list stands on.
        private static func theMenusComeUp(_ main: MainWindowController) async throws {
            let ear = MenuEar()
            defer { ear.rest() }
            await press(".")
            try await hold("the open chat's menu comes up under its button: \(ear.rows.count) rows") {
                ear.menu === main.actionsMenu && ear.rows.count > 5
            }
            await press("m")
            try await hold("and the listed chat's under its row: \(ear.rows.count) rows") {
                ear.menu !== main.actionsMenu && ear.rows.count > 3
            }
            try await hold("and both leave the keyboard where it was") { isCommanding(main) }
        }

        private static func thingsArePressedByTheirLetters(_ main: MainWindowController) async throws {
            let layer = KeyLayer.shared
            await press("s")
            let marks = layer.readout
            try await hold("s puts letters on what can be pressed: \(marks.count)") { layer.isHinting && marks.count > 25 }
            try await hold("no two alike") { Set(marks.map(\.label)).count == marks.count }
            await press("<esc>")
            try await hold("Escape takes them away") { !layer.isHinting && isCommanding(main) }
            await press("s")
            guard let masters = layer.readout.first(where: { $0.words.localizedCaseInsensitiveContains(MasterWords.title) }) else {
                throw SelfTestFailure("Masters has letters: \(layer.readout.map(\.words).prefix(12))")
            }
            await press(masters.label)
            try await hold("its letters press Masters") { !layer.isHinting && hasOpenedOne(main) && NSApp.keyWindow?.title == MasterWords.title }
            await everythingHasOpened()
            await press("s")
            try await hold("and s works in a window of its own: \(layer.isHinting) \(layer.readout.map(\.words).prefix(6))") {
                layer.isHinting && layer.readout.count > 2
            }
            await press("<esc><esc>")
            try await hold("which Escape closes") { others(than: main).isEmpty && isCommanding(main) }
        }

        /// The list goes on moving under a hand that has read the letters on it, each view standing for
        /// another chat the next moment.
        private static func lettersStayWithTheirChats(_ main: MainWindowController) async throws {
            let layer = KeyLayer.shared
            func place(_ id: String) -> Int? { main.sidebar.visible.firstIndex { $0.entries.first?.session.id == id } }
            func letters(_ home: String) -> String? {
                layer.readout.first { $0.target.view is NSTableRowView && $0.target.home == home }?.label
            }
            guard let entry = main.sidebar.visible.dropFirst(4).first?.entries.first else { throw SelfTestFailure("a fifth chat is listed") }
            let home = "chat/" + ChatSelection.key(entry), id = entry.session.id, before = open(main)
            await press("s")
            try? await Task.sleep(for: .seconds(KeyHints.secondLook * 2))
            let label = letters(home)
            let stood = place(id)
            try await hold("the fifth chat has letters") { label != nil && open(main) != id }
            main.sidebar.togglePinned(entry)
            try await hold("pinned under them it goes up the list: \(stood ?? -1) to \(place(id) ?? -1)") { place(id).map { $0 < stood ?? 0 } == true }
            try await hold("and its letters go with it: \(letters(home) ?? "-") for \(label ?? "-")") { letters(home) == label }
            await press(label ?? "")
            try await hold("so they still open it: \(open(main) ?? "-")") { open(main) == id && !layer.isHinting }
            main.sidebar.togglePinned(entry)
            try await goes(to: before, by: before.flatMap(place).map { "\($0 + 1)" } ?? "", "a number goes back", main)
        }

        /// A list that is just putting its rows back when the letters go up, or fading them in.
        private static func lettersReachWhatComesLate(_ main: MainWindowController) async throws {
            guard let window = main.window else { throw SelfTestFailure("no window to put letters on") }
            let layer = KeyLayer.shared, list = main.sidebar.tableView
            func rows() -> Int { layer.readout.filter { $0.target.view is SidebarRowView }.count }
            func begin(whileUnseen: Bool) {
                if whileUnseen { list.alphaValue = 0 } else { list.reloadData() }
                layer.begin(in: window)
                list.alphaValue = 1
            }
            begin(whileUnseen: false)
            let all = rows()
            try await hold("a list told to read itself again has letters at once: \(all)") { all > 4 }
            begin(whileUnseen: true)
            let first = rows()
            try await hold("one that was not to be seen has none: \(first)") { first == 0 }
            try await hold("and gets them a moment later: \(rows()) of \(all)", within: 2) { rows() == all }
            begin(whileUnseen: true)
            await press(layer.readout.last { $0.label.count > 1 }.map { String($0.label.prefix(1)) } ?? "")
            try? await Task.sleep(for: .seconds(KeyHints.secondLook * 2))
            try await hold("but not once a letter has been typed: \(rows())") { layer.isHinting && rows() == 0 }
            await press("<esc>")
            try await hold("and Escape takes them all away") { !layer.isHinting }
        }

        /// The answers to an approval have their keys written on them, so those letters choose them while
        /// letters are up too, and nothing else.
        private static func anApprovalKeepsItsLetters(_ main: MainWindowController) async throws {
            let layer = KeyLayer.shared
            let asking = "demo-c3"
            guard let at = main.sidebar.visible.firstIndex(where: { $0.entries.first?.session.id == asking }), at < 9 else {
                throw SelfTestFailure("no chat that waits for an approval among the first nine")
            }
            let before = open(main)
            try await goes(to: asking, by: "\(at + 1)", "a chat that waits for an approval", main) {
                !main.transcript.pendingStack.arrangedSubviews.isEmpty
            }
            await press("s")
            let marks = layer.readout
            for (id, title) in [("approve.once", "Allow once"), ("approve.always", "Always allow"), ("approve.deny", "Deny")] {
                let written = main.shortcuts.effective[id]?.first ?? "-"
                let own = marks.filter { $0.label.contains(written) }
                try await hold("only “\(title)” is chosen by the letter written on it, \(written): \(own.map { ($0.label, $0.words) })") {
                    own.count == 1 && own[0].label == written && own[0].words == Localized.text(title)
                }
            }
            await press("<esc>")
            guard let before, let back = main.sidebar.visible.firstIndex(where: { $0.entries.first?.session.id == before }), back < 9
            else { return }
            try await goes(to: before, by: "\(back + 1)", "and back", main)
        }

        private static func aPopoverHasItsKeysToItself(_ main: MainWindowController) async throws {
            let composer = main.transcript.composer
            let level = composer.displayedEffort()
            var heard: [NSWindow] = []
            let reader = EventLine.add(.keyDown, ahead: true) { event in
                event.window.map { heard.append($0) }
                return event
            }
            defer { EventLine.remove(reader) }
            await press("<c-a-m>")
            try await hold("ctrl+alt+m brings the dial, which has the keyboard") {
                composer.dialPopover?.isShown == true && main.window?.keyboardHolder !== main.window
            }
            heard = []
            await press("<down>")
            try await hold("a key in it is said to be its own, not the window's behind it") {
                heard.last != nil && heard.last === main.window?.keyboardHolder && heard.last !== main.window
            }
            await press("<up>1")
            try await hold("1 is its first level: \(composer.displayedEffort() ?? "-")") { composer.displayedEffort() == "low" }
            await press("<esc>")
            try await hold("Escape closes it, and the next key is a command again") {
                composer.dialPopover?.isShown != true && isCommanding(main) && main.window?.keyboardHolder === main.window
            }
            await press("i<c-a-m>")
            try await hold("it opens over a message being written too") { composer.dialPopover?.isShown == true }
            if let level, let rung = composer.effortOptions().firstIndex(of: level), rung < 9 { await press("\(rung + 1)") }
            await press("<esc>")
            try await hold("and gives the keyboard back to it") { composer.dialPopover?.isShown != true && composer.editorHasFocus }
            await press("<esc><esc>")
            try await hold("Escape leaves the box") { isCommanding(main) }
        }

        private static func tabComesToEverythingInAWindow(_ main: MainWindowController) async throws {
            await press("N")
            try await hold("N asks from anywhere") { QuickAskPanel.frontmost?.isVisible == true && QuickAskPanel.frontmost?.editor.hasFocus == true }
            guard let ask = QuickAskPanel.frontmost else { return }
            await press("why")
            try await hold("what is typed is the question: \(ask.editor.textView.string)") { ask.editor.textView.string == "why" }
            await press("<c-tab>")
            try await hold("ctrl+Tab goes on to the controls") { KeyLayer.shared.walk?.window === ask && !ask.editor.hasFocus }
            await press("x")
            try await hold("a letter goes back to the words: \(ask.editor.textView.string)") {
                ask.editor.hasFocus && ask.editor.textView.string == "whyx" && KeyLayer.shared.walk == nil
            }
            await press("<c-tab><esc>")
            try await hold("Escape only brings the keyboard back") { ask.isVisible && ask.editor.hasFocus && ask.editor.vim.mode == .insert }
            await press("<esc>")
            try await hold("then makes the letters commands") { ask.isVisible && ask.editor.vim.mode == .normal }
            await press("<esc>")
            try await hold("and then closes it") { others(than: main).isEmpty && isCommanding(main) }
            try await returnAsks(main)
        }

        /// Return asks from INSERT, with vim on as without it, and the question goes nowhere from here.
        private static func returnAsks(_ main: MainWindowController) async throws {
            await press("N")
            try await hold("N asks again") { QuickAskPanel.frontmost?.isVisible == true && QuickAskPanel.frontmost?.editor.hasFocus == true }
            guard let ask = QuickAskPanel.frontmost else { return }
            var asked = 0
            ask.onAsk = { _, _, _, answer in
                asked += 1
                answer(nil)
            }
            await press("why<cr>")
            try await hold("Return asks, and wrote \(ask.editor.textView.string.debugDescription) instead") { asked == 1 }
            try await hold("and the panel is gone") { others(than: main).isEmpty && isCommanding(main) }
        }

        /// Escape in a window that has no way to close leaves it where it is, and the app standing.
        private static func whatCannotCloseStays(_ main: MainWindowController) async throws {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 300, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let button = NSButton(title: "Stay", target: nil, action: nil)
            window.contentView?.addSubview(button)
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(button)
            try await hold("a window that cannot close has the keyboard") { NSApp.keyWindow === window }
            await press("<esc><esc>")
            try await hold("and keeps it through Escape") { window.isVisible && NSApp.keyWindow === window }
            window.orderOut(nil)
            main.window?.makeKeyAndOrderFront(nil)
            LiveKeys.settle()
            try await hold("then the chats have it back") { isCommanding(main) }
        }

        /// An arrow goes from one agent to the next, what the keyboard is on is ringed, and its number looks
        /// closer at an agent from anywhere.
        private static func theColosseumIsWalked(_ main: MainWindowController) async throws {
            main.openSurface(named: "colosseum")
            try await hold("the Colosseum has the keyboard") {
                main.colosseum?.window?.isKeyWindow == true && main.colosseum?.passage.standing == .open
                    && main.colosseum?.stage?.buttons.agents.isEmpty == false
            }
            guard let buttons = main.colosseum?.stage?.buttons else { return }
            func ringed() -> ColosseumControl? {
                buttons.order.first { $0 === main.colosseum?.window?.firstResponder && $0.frame == buttons.ringPlace }?.control
            }
            try await hold("nothing is ringed before a key asks for it") { buttons.ringPlace == nil }
            await press("<right>")
            try await hold("an arrow rings the first agent") { ringed()?.kind == .agent }
            let first = ringed()?.id
            await press("l")
            try await hold("and the next one goes on from it") { ringed() != nil && ringed()?.id != first }
            await press("1")
            try await hold("a number looks closer at its agent") { main.colosseum?.look.isShown == true }
            await press("<esc>")
            try await hold("Escape only leaves the closer look") {
                main.colosseum?.look.isShown == false && main.colosseum?.passage.standing == .open
            }
            try await anApprovalIsHeld(buttons)
            await press("<esc>")
            try await hold("and then the Colosseum") { others(than: main).isEmpty && isCommanding(main) }
        }

        /// In the Colosseum an approval counts once it was held, by its letter as by Return.
        private static func anApprovalIsHeld(_ buttons: ColosseumButtons) async throws {
            func letter() -> String? {
                KeyLayer.shared.readout.first { ($0.target.view as? ColosseumButton)?.control?.kind == .approve }?.label
            }
            try await hold("an agent asks for something: \(buttons.order.compactMap(\.control?.kind))", within: 20) {
                buttons.order.contains { $0.control?.kind == .approve }
            }
            await press("s")
            guard let short = letter() else { throw SelfTestFailure("Approve has no letter: \(KeyLayer.shared.readout.map(\.words))") }
            await send(short, isUp: false)
            try await hold("the letter of Approve takes hold of it", within: 0.5) { buttons.isHolding }
            await send(short, isUp: true)
            try await hold("and lets go with the key, for nothing", within: 0.5) { !buttons.isHolding }
            await press("s")
            guard let long = letter() else { throw SelfTestFailure("Approve was answered by a key that was not held") }
            await send(long, isUp: false)
            try await hold("held by it", within: 0.5) { buttons.isHolding }
            try await hold("until it counts", within: 3) { !buttons.isHolding }
            await send(long, isUp: true)
        }

        private static func wordsAreNotThrownAwayUnasked(_ main: MainWindowController) async throws {
            main.openSurface(named: "master-editor")
            try await hold("the master editor comes up") { main.window != nil && NSApp.keyWindow?.isSheet == true }
            guard let editor = NSApp.keyWindow, let masters = editor.sheetParent else { return }
            await everythingHasOpened()
            func question() -> NSWindow? { editor.attachedSheet }
            func standsOn() -> String? {
                question().flatMap { asked in KeyLayer.shared.walked(in: asked)?.words }
            }
            if !KeyLayer.types(in: editor) { await press("<tab>") }
            try await hold("Tab goes into its first field") { KeyLayer.types(in: editor) }
            await press("zz<esc>")
            try await hold("Escape stops the typing and closes nothing") { editor.isVisible && !KeyLayer.types(in: editor) && question() == nil }
            await press("<esc>")
            try await hold("and then asks before the words go") { question() != nil }
            try await hold("standing on the way back: \(standsOn() ?? "-")") { standsOn() == Localized.text("Cancel") }
            await press("<cr>")
            try await hold("so Return loses nothing") { question() == nil && editor.isVisible }
            await press("<esc>")
            try await hold("Escape asks again") { question() != nil && standsOn() != nil }
            await press("<tab>")
            try await hold("Tab comes to the other answer: \(standsOn() ?? "-")") { standsOn() == Localized.text("Discard") }
            await press("<cr>")
            try await hold("which throws them away") { !editor.isVisible && masters.attachedSheet == nil }
            await press("<esc>")
            try await hold("and Escape closes Masters under it") { others(than: main).isEmpty && isCommanding(main) }
        }

        /// AppKit asks its own monitors in no order at all, so whoever opened last could be asked last.
        private static func theNewestIsAskedFirst() async throws {
            var asked: [String] = []
            func reader(_ name: String, ahead: Bool = false) -> EventLine.Reader {
                EventLine.add(.keyDown, ahead: ahead) { event in
                    asked.append(name)
                    return event
                }
            }
            let line = [reader("window"), reader("letters", ahead: true), reader("sheet")]
            await press("<c-a-q>")
            line.forEach { EventLine.remove($0) }
            try await hold("letters are asked first and then what opened last: \(asked)") { asked == ["letters", "sheet", "window"] }
        }
    }
#endif
