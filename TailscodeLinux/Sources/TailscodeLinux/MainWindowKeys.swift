import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension MainWindow {
    /// Hands the window's keys to `handleKey`, and says what is wrong with the rebinding file when
    /// something is.
    func installKeymap(on window: UnsafeMutablePointer<GtkWidget>) {
        let root = UInt(bitPattern: window)
        Gtk.onKeyRelease(window) { [weak self] keyval, _ in
            Gtk.onMain { [weak self] in
                self?.splitHost.orderedPanes.forEach { $0.dictation.keyReleased(keyval: keyval) }
                ColosseumDoor.shared?.handleRelease(keyval)
            }
        }
        Gtk.onKey(window, overMenus: true) { [weak self] keyval, state in
            guard let self, let base = UnsafeMutableRawPointer(bitPattern: root) else { return false }
            return self.handleKey(keyval: keyval, state: state, in: ptr(base))
        }
        if !shortcuts.issues.isEmpty {
            activePane.setNotice(
                Localized.text(
                    "Keybindings: %@", shortcuts.issues.joined(separator: " · ")))
        }
    }

    /// Normal mode owns the letters; focusing anything that takes text hands them back, and the
    /// terminal keeps everything but Ctrl+Shift and zoom. The composer key first goes to
    /// whichever pane's composer actually has focus, and that pane becomes the focused one before
    /// the key acts — so typing into a pane and commanding it are never two different panes. False
    /// leaves the key to the widget that has the focus.
    func handleKey(keyval: UInt32, state: UInt32, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        lastKeyval = keyval
        if let taken = KeyLayer.shared.reads(keyval: keyval, state: state, in: window, asking: isCovered) {
            return taken
        }
        if keySheet.isUp { return KeyChord.canonical(keyval: keyval, state: state).map(keySheet.handleKey) ?? false }
        if splitHost.orderedPanes.contains(where: { $0.dictation.handleKey(keyval: keyval, state: state) }) {
            return true
        }
        if let taken = ColosseumDoor.shared?.handleKey(keyval, state)
            ?? SheetStack.shared?.handleKey(keyval: keyval, state: state)
        {
            return taken || showsKeysOnTop(keyval, state: state, in: window)
        }
        if keyval == Keymap.escape {
            let pane = splitHost.activePane
            if let preview = pane.preview {
                if preview.cancelFoldDrag() { return true }
                pane.leaveSlots(except: nil)
                return true
            }
        }
        if agentsEntry?.ownsKey(keyval, state: state, in: window) == true { return false }
        if splitHost.orderedPanes.contains(where: {
            $0.brains.handleKey(keyval: keyval, state: state)
        }) {
            return true
        }
        if keyval == Keymap.escape,
            splitHost.orderedPanes.contains(where: { $0.rails.escape() })
        {
            return true
        }
        if let chord = KeyChord.canonical(keyval: keyval, state: state), opensFoldedPane(chord, in: window) {
            return true
        }
        for pane in splitHost.orderedPanes where pane.composerHasFocus() {
            splitHost.focus(pane, grabKeyboard: false)
            if let handled = pane.handleComposerKey(keyval: keyval, state: state) {
                return handled
            }
            break
        }
        if let pane = splitHost.orderedPanes.first(where: { $0.drawingHasFocus || $0.pageHasFocus }) {
            splitHost.focus(pane, grabKeyboard: false)
            focused = .transcript
        }
        guard let chord = KeyChord.canonical(keyval: keyval, state: state) else {
            return false
        }
        if pendingChords.isEmpty, Gtk.dividerOwnsKey(keyval, state: state, in: window) {
            return false
        }
        if pendingChords.isEmpty,
            listTakesArrow(keyval: keyval, state: state) || calendarTakesArrow(keyval: keyval, state: state)
        {
            return true
        }
        let context = keyContext(in: window)
        if activePane.chooserShown { followTerminal() }
        if context == .normal, focused == .transcript, pendingChords.isEmpty,
            activePane.handleChooserChord(chord)
        {
            return true
        }
        if pendingChords.isEmpty, context == .insert || (context == .normal && focused == .transcript),
            activePane.handleWatchChord(chord, typing: context == .insert)
        {
            return true
        }
        if context == .normal, focused == .transcript, pendingChords.isEmpty,
            activePane.handleVideoChord(chord)
        {
            return true
        }
        if focused == .transcript, pendingChords.isEmpty {
            if let taken = activePane.handleWebChord(chord, typing: context == .insert) { return taken }
            if activePane.handleDrawChord(chord) { return true }
        }
        if context == .normal, focused == .transcript, pendingChords.isEmpty,
            activePane.handlePreviewChord(chord)
        {
            return true
        }
        let resolution = shortcuts.resolve(
            chord, context: context, pending: pendingChords, awaitingApproval: context == .normal && awaitsApproval)
        let wasPending = !pendingChords.isEmpty
        switch resolution {
        case .run(let action):
            pendingChords = []
            return context == .normal ? command(action) : perform(action)
        case .pending(let chords):
            pendingChords = chords
            return true
        case .unbound:
            pendingChords = []
            return wasPending
        }
    }

    /// The keys that show keys work over a sheet and in the Colosseum too, where nothing is being typed
    /// and what covers the chats had no use for them.
    private func showsKeysOnTop(
        _ keyval: UInt32, state: UInt32, in window: UnsafeMutablePointer<GtkWidget>
    ) -> Bool {
        guard !Gtk.focusTakesText(window), let chord = KeyChord.canonical(keyval: keyval, state: state) else { return false }
        return KeyLayer.shared.showsKeys(chord, in: window)
    }

    /// Re-reads the rebinding file and everything derived from it, live, and says on the notice line
    /// what is wrong in it if something is.
    func reloadShortcuts(announce: Bool = true) {
        shortcuts = ShortcutSet.load()
        pendingChords = []
        if shortcuts.issues.isEmpty {
            if announce { toast(Localized.text("Shortcuts reloaded")) }
        } else {
            activePane.setNotice(
                Localized.text(
                    "Keybindings: %@", shortcuts.issues.joined(separator: " · ")))
        }
    }

    /// Runs an action asked for by a key that was a command rather than typing. With vim on the
    /// keyboard stays with the commands wherever the action goes, so the key after it is one too.
    func command(_ action: KeyAction) -> Bool {
        isCommanding = Preferences.vimComposer
        defer { isCommanding = false }
        return perform(action)
    }

    /// Ctrl+C over a selection means copy everywhere else on the desktop; only with nothing
    /// selected does the stop binding mean "stop the turn". Conversation verbs land on the
    /// focused pane; the split verbs work the tree itself.
    func perform(_ action: KeyAction) -> Bool {
        if walksCalendar(ChatCalendarKey(action)) || walksChats(action) { return true }
        if let verb = BulkChatAction.verb(for: action, among: markedVerbs) {
            perform(bulk: verb)
            return true
        }
        if action.isAboutAConversation, activePane.isAnswering { return missesAConversation() }
        switch action {
        case .focus(let pane): focus(pane)
        case .cycleForward: focus(nextPane(after: focused, by: 1))
        case .cycleBackward: focus(nextPane(after: focused, by: -1))
        case .selectNext: move(by: 1)
        case .selectPrevious: move(by: -1)
        case .selectFirst: cursor = 0; openCursor()
        case .selectLast: cursor = max(0, visible.count - 1); openCursor()
        case .openSelected: openCursor()
        case .chatBack: return stepTrail(.back)
        case .chatForward: return stepTrail(.forward)
        case .scrollDown: activePane.scroll(by: 60)
        case .scrollUp: activePane.scroll(by: -60)
        case .halfPageDown: activePane.scroll(byPages: 0.5)
        case .halfPageUp: activePane.scroll(byPages: -0.5)
        case .scrollTop: activePane.scroll(toEnd: false)
        case .scrollBottom: activePane.scroll(toEnd: true)
        case .previousPrompt: activePane.jumpPrompt(by: -1)
        case .nextPrompt: activePane.jumpPrompt(by: 1)
        case .showChapters: activePane.openChapters(at: nil)
        case .copyLastAnswer: activePane.copyLastAnswer()
        case .insert:
            focused = .transcript
            followTerminal()
            guard !activePane.enterSlot() else { return true }
            activePane.editor.enter(with: KeyboardReading.entry(for: lastKeyval))
        case .leaveInsert:
            if clearMarks() { return true }
            let pane = activePane
            if pane.findShown {
                pane.setFindShown(false)
                return true
            }
            if typesNothing, clearFilterWords() { return true }
            pane.dismissCompletion()
            focused = .transcript
            pane.leaveComposer()
        case .search: startFiltering()
        case .send: activePane.sendFromComposer()
        case .dictate: activePane.dictation.chordDown(keyval: lastKeyval)
        case .stop:
            if let window, let focused = tailscode_focused_widget(window),
                let selection = tailscode_label_selection(focused)
            {
                Gtk.copyToClipboard(String(cString: selection))
                g_free(selection)
                toast(Localized.text("Copied"))
            } else {
                activePane.stopTurn()
            }
        case .toggleHelp: toggleKeySheet()
        case .showHints: showHints()
        case .toggleKeyCaps: toggleKeyCaps()
        case .chatMenu: presentCursorMenu()
        case .chatActions: presentActionsMenu()
        case .filterMenu: openFilterPanel()
        case .attach: activePane.openAttach()
        case .call: activePane.pressCall()
        case .openMasters: presentMasters()
        case .openSchedules: presentScheduled()
        case .reload: Task { [weak self] in await self?.refresh() }
        case .allowOnce: activePane.respondToFirstPermission(.once)
        case .allowAlways: activePane.respondToFirstPermission(.always)
        case .deny: activePane.respondToFirstPermission(.reject)
        case .newChat: presentNewChat()
        case .toggleSaved:
            if let entry = activePane.entry { toggleSaved(entry) }
        case .findInConversation: activePane.setFindShown(true)
        case .zoomIn: UIScale.step(0.1)
        case .zoomOut: UIScale.step(-0.1)
        case .zoomReset: UIScale.reset()
        case .toggleSidebar: togglePane(.sidebar)
        case .toggleFiles: return false
        case .toggleTerminal: togglePane(.terminal)
        case .toggleAgents: toggleAgents()
        case .commandPalette: activePane.popupCommandPalette()
        case .effortHotter: activePane.stepEffort(by: 1)
        case .effortColder: activePane.stepEffort(by: -1)
        case .modelDial: activePane.openModelDial()
        case .presetNext: activePane.stepPreset(by: 1)
        case .presetPrevious: activePane.stepPreset(by: -1)
        case .preset(let number): activePane.takePreset(number: number)
        case .archiveSelected:
            if let entry = activePane.entry { toggleArchived(entry) }
        case .toggleArchiveView: setArchiveShown(!showingArchive)
        case .toggleCalendar: return toggleCalendar()
        case .calendarStep(let step): return stepCalendar(step)
        case .toggleUnreadFilter: toggleUnreadFilter()
        case .toggleUnreadSelected: toggleUnreadSelected()
        case .renameSelected:
            if let entry = activePane.entry, let backend = activePane.backend,
                backend.capabilities.supportsRenaming
            {
                presentRename(entry: entry, backend: backend)
            }
        case .forkSelected:
            if let entry = activePane.entry, let backend = activePane.backend,
                backend.capabilities.supportsForking
            {
                fork(entry: entry, backend: backend)
            }
        case .deleteSelected: deleteMarkedOrCursor()
        case .toggleMarked: toggleMarkAtCursor()
        case .toggleMarkAll: toggleMarkAll()
        case .copySessionID:
            if let entry = activePane.entry {
                Gtk.copyToClipboard(entry.session.id)
                toast(Localized.text("Copied"))
            }
        case .copyProjectPath:
            if let directory = activePane.entry?.session.projectFolder {
                Gtk.copyToClipboard(directory)
                toast(Localized.text("Copied"))
            }
        case .splitPane(let axis):
            focused = .transcript
            splitHost.splitActive(axis: axis)
        case .splitAtTerminal(let axis):
            splitAtTerminal(axis: axis)
        case .closeSplit:
            splitHost.closeActive()
        case .focusSplit(let direction):
            focused = .transcript
            _ = splitHost.focusNeighbor(direction)
        case .zoomSplit:
            splitHost.zoomActive()
        case .equalizeSplits:
            splitHost.equalize()
        case .exchangeSplit:
            splitHost.exchangeActive()
        case .cycleSplit, .promoteSplit, .rotateSplits, .moveSplitToEdge, .resizeSplit,
            .arrangeSplits:
            focused = .transcript
            splitHost.perform(action)
        case .pinSplit:
            guard splitHost.supportsDensity else { return false }
            splitHost.togglePinActive()
        case .parkSplit:
            guard splitHost.supportsDensity else { return false }
            splitHost.toggleParkActive()
        case .toggleProjectScope:
            toggleProjectScope()
        case .quickAsk:
            presentQuickAsk()
        case .openSettings: presentSettings()
        case .openServers: presentServers()
        case .openUpdates: presentUpdates()
        case .openUsage: presentUsage()
        case .toggleAppearance: toggleAppearance()
        case .toggleCompactTools: toggleCompactTools()
        case .toggleVimComposer: toggleVimComposer()
        case .toggleFullscreen: toggleFullscreen()
        case .openChat(let number): openChat(number: number)
        }
        return true
    }

    /// A key for the box or the words of a chat, in a pane that holds none. A page being typed in may have a
    /// use for it; anywhere else the person is told why nothing came of it.
    private func missesAConversation() -> Bool {
        guard activePane.page?.keyboard != .page else { return false }
        toast(Localized.text("No conversation open"))
        return true
    }

    /// The headless driver's chord: a registered sequence resolved through the same shortcut set a
    /// key press goes through, so a scripted `ctrl+w a` and a typed one are the same code path.
    func driveChords(_ spec: String) {
        guard let (_, chords) = KeySpec.parse(spec) else {
            FileHandle.standardOutput.write(Data("CHORD unreadable \(spec)\n".utf8))
            return
        }
        for chord in chords {
            switch shortcuts.resolve(
                chord, context: .normal, pending: pendingChords, awaitingApproval: false)
            {
            case .run(let action):
                pendingChords = []
                _ = perform(action)
            case .pending(let held):
                pendingChords = held
            case .unbound:
                pendingChords = []
            }
        }
        reportOrder("CHORD \(spec)")
    }

    /// The viewer sheet as the driver drives it. `open` or `open:<key or number>` raises it over the
    /// active conversation's pictures, `stage` over the Studio's picture; `next`, `prev`, `first`,
    /// `last`, `zoom`, `fit`, `in`, `out`, `actual`, `copy`, `save` and `close` are the viewer's own
    /// commands; `hold0.45` and `release` photograph the middle of its motion; `key:<chord>` sends a
    /// key through the same routing a typed one takes; `keys` names the pictures; and every verb
    /// answers with where the stack stands, so a script can read the order the sheets close in.
    func driveViewer(_ argument: String) {
        let stack = SheetStack.shared
        let viewer = MediaViewer.current
        switch argument {
        case "open":
            activePane.driverOpenGallery()
        case _ where argument.hasPrefix("open:"):
            let name = String(argument.dropFirst(5))
            let keys = activePane.galleryKeys
            let chosen = Int(name).flatMap { keys.indices.contains($0) ? keys[$0] : nil } ?? name
            activePane.driverOpenGallery(key: chosen)
        case "stage":
            StudioSheet.current?.imagePane?.driverAct("open")
        case "keys":
            FileHandle.standardOutput.write(
                Data("VIEWERKEYS \(activePane.galleryKeys.joined(separator: " "))\n".utf8))
        case "next": viewer?.perform(.next)
        case "prev": viewer?.perform(.previous)
        case "first": viewer?.perform(.first)
        case "last": viewer?.perform(.last)
        case "zoom": viewer?.perform(.toggleZoom)
        case "fit": viewer?.perform(.fit)
        case "in": viewer?.perform(.zoomIn)
        case "out": viewer?.perform(.zoomOut)
        case "actual": viewer?.perform(.actualSize)
        case "versions": viewer?.perform(.versions)
        case "feed": viewer?.perform(.feed)
        case "copy": viewer?.perform(.copy)
        case "save": viewer?.perform(.save)
        case "close": viewer?.perform(.close)
        case "release": viewer?.sheetLayer.release()
        case _ where argument.hasPrefix("hold"):
            if let presence = Double(argument.dropFirst(4)) { viewer?.sheetLayer.hold(at: presence) }
        case _ where argument.hasPrefix("leave"):
            if let presence = Double(argument.dropFirst(5)) { viewer?.stagedLeave(at: presence) }
        case "flight":
            FileHandle.standardOutput.write(Data("FLIGHT \(viewer?.flightSummary ?? "no viewer")\n".utf8))
        case _ where argument.hasPrefix("key:"):
            driveKey(String(argument.dropFirst(4)), through: stack)
        default:
            break
        }
        let toplevels = Int(g_list_model_get_n_items(gtk_window_get_toplevels()))
        FileHandle.standardOutput.write(
            Data(
                "VIEWER depth=\(stack?.depth ?? 0) chords=\(stack?.conversationChordsEnabled ?? true) toplevels=\(toplevels) studio=\(StudioSheet.shared?.state ?? .closed) viewer=\(viewer?.summary ?? "-")\n"
                    .utf8))
    }

    /// The feed's own verbs: open the newest turn's or the one an argument names by its place among
    /// the lines the chat draws, press a tile, filter, scroll and close.
    func driveFeed(_ argument: String) {
        let fields = argument.split(separator: ":").map(String.init)
        let value = fields.dropFirst().first.flatMap(Int.init) ?? 0
        let sheet = PictureFeedSheet.current
        switch fields.first {
        case "press": sheet?.driverPress(value)
        case "filter": sheet?.driverFilter(value)
        case "scroll": sheet?.driverScroll(Double(value))
        case "close": sheet?.dismiss()
        case "story": sheet?.driverStory()
        case "unfold": sheet?.driverUnfold()
        case "bench": benchFeed(seconds: max(value, 3))
        case "say": break
        default:
            let turns = activePane.lastFullRows.compactMap { row -> String? in
                guard case .pictureFeed(let line) = row.kind else { return nil }
                return line.turn
            }
            let at = fields.first.flatMap(Int.init) ?? turns.count - 1
            if turns.indices.contains(at) { activePane.presentFeed(turn: turns[at]) }
        }
        FileHandle.standardOutput.write(Data("FEED \(PictureFeedSheet.current?.summary ?? "none")\n".utf8))
    }

    private func benchFeed(seconds: Int) {
        let turn = activePane.lastFullRows.reversed().lazy.compactMap { row -> String? in
            guard case .pictureFeed(let line) = row.kind else { return nil }
            return line.turn
        }.first
        guard let turn, let window else { return }
        SettingsBench.runFeed(
            in: window, seconds: seconds, open: { activePane.presentFeed(turn: turn) },
            summary: { PictureFeedSheet.current?.summary ?? "none" })
    }

    /// A key sent through the stack the way the window's own controller sends one, so the order the
    /// sheets answer in is the order a person would find.
    func driveKey(_ spec: String, through stack: SheetStack?) {
        let keyval: UInt32
        var state: UInt32 = 0
        switch spec {
        case "esc": keyval = Keymap.escape
        case "left": keyval = 0xFF51
        case "right": keyval = 0xFF53
        case "home": keyval = 0xFF50
        case "end": keyval = 0xFF57
        case "space": keyval = 0x20
        case "ctrl+w":
            keyval = 0x77
            state = KeyChord.controlMask
        case "ctrl+c":
            keyval = 0x63
            state = KeyChord.controlMask
        case "ctrl+s":
            keyval = 0x73
            state = KeyChord.controlMask
        case "ctrl+1":
            keyval = 0x31
            state = KeyChord.controlMask
        default: keyval = spec.unicodeScalars.first.map { UInt32($0.value) } ?? 0
        }
        let taken = stack?.handleKey(keyval: keyval, state: state)
        FileHandle.standardOutput.write(
            Data("VKEY \(spec) taken=\(taken.map { "\($0)" } ?? "conversation")\n".utf8))
    }

    /// The tree as the driver reads it: how many panes, what shape, which holds the focus and in
    /// what reading order, by the first characters of each pane's id.
    func reportOrder(_ label: String) {
        let layout = splitHost.layout
        let order = layout.paneIDs.map { String($0.raw.prefix(4)) }.joined(separator: ",")
        let focus = layout.paneIDs.firstIndex(of: layout.focusedPane) ?? -1
        FileHandle.standardOutput.write(
            Data(
                "\(label) panes=\(layout.paneCount) shape=\(SplitEven.shape(of: layout)) focus=\(focus) zoom=\(layout.zoomedPane != nil) order=\(order)\n"
                    .utf8))
    }

    /// A divider key without a keyboard: divider `index` takes focus and the key the second
    /// field names (`left`, `right`, `shift+left`, `home`, `end`) moves it.
    func driveDividerKey(_ argument: String) {
        let fields = argument.split(separator: ",").map(String.init)
        let index = Int(fields.first ?? "") ?? 0
        let word = fields.count > 1 ? fields[1] : "right"
        let key: DividerKey
        switch word {
        case "left", "up": key = .back(large: false)
        case "shift+left", "shift+up": key = .back(large: true)
        case "right", "down": key = .forward(large: false)
        case "shift+right", "shift+down": key = .forward(large: true)
        case "home": key = .lowest
        default: key = .highest
        }
        let moved = splitHost.driveDivider(index, key: key)
        FileHandle.standardOutput.write(Data("DIVKEY \(index) \(word) moved=\(moved)\n".utf8))
    }

    /// A pane strip dragged onto another pane: `target,u,v,source` are the target pane's index,
    /// where in it the pointer is as a fraction, and the dragged pane's index.
    func drivePaneDrag(_ argument: String, drop: Bool) {
        let fields = argument.split(separator: ",").map(String.init)
        let target = Int(fields.first ?? "") ?? 0
        let u = Double(fields.count > 1 ? fields[1] : "0.5") ?? 0.5
        let v = Double(fields.count > 2 ? fields[2] : "0.5") ?? 0.5
        let source = Int(fields.count > 3 ? fields[3] : "0") ?? 0
        let panes = splitHost.orderedPanes
        guard panes.indices.contains(target), panes.indices.contains(source) else {
            FileHandle.standardOutput.write(Data("PDROP no-target\n".utf8))
            return
        }
        let pane = panes[target]
        let x = u * Double(gtk_widget_get_width(pane.frame))
        let y = v * Double(gtk_widget_get_height(pane.frame))
        if drop {
            let took = splitHost.receivePaneDrop(
                PaneMovePayload(pane: panes[source].id).encoded, on: pane.id, x: x, y: y)
            FileHandle.standardOutput.write(
                Data("PDROP took=\(took) panes=\(splitHost.paneCount)\n".utf8))
        } else {
            splitHost.hover(pane, moving: panes[source].id, x: x, y: y)
            FileHandle.standardOutput.write(
                Data("PDRAG \(splitHost.dropSummary) caption=\(splitHost.dropCaptionText)\n".utf8))
        }
    }

    /// One key walks in and out of a project: scoped, `p` restores the whole list; unscoped, it
    /// reads the project off the row under the cursor — or the conversation on screen when the
    /// cursor has nothing — and the sidebar becomes that project's own board.
    func toggleProjectScope() {
        guard projectScope == nil else { return setProjectScope(nil) }
        let entry =
            cursor < visible.count ? visible[cursor].lead?.entry : activePane.entry
        guard let entry else { return }
        setProjectScope(ProjectScope(of: entry))
    }

    func setProjectScope(_ scope: ProjectScope?) {
        setLens(listLens.placed(scope.map { .project($0) } ?? .all))
        FileHandle.standardOutput.write(
            Data("SCOPE \(scope.map(\.name) ?? "off")\n".utf8))
    }

    /// `x` means every marked chat when any are marked and the row under the cursor when none are
    /// — one key, so a selection never needs a second gesture to be spent. The single-row path
    /// keeps its own confirm, which names the server the chat is being taken from; it must never
    /// silently delete whatever a background pane was holding.
    func deleteMarkedOrCursor() {
        guard marks.isEmpty else {
            perform(bulk: .delete)
            return
        }
        guard cursor < visible.count, let entry = visible[cursor].lead?.entry else { return }
        Task { [weak self] in
            let profiles = await ServerDirectory.shared.profiles()
            guard let profile = profiles.first(where: { $0.id == entry.profileID }),
                let backend = await ServerDirectory.shared.backend(for: profile)
            else { return }
            Gtk.onMain { [weak self] in
                self?.presentDelete(entry: entry, backend: backend)
            }
        }
    }

    func toggleUnreadSelected() {
        guard let entry = activePane.entry else { return }
        let unread = SessionSeenStore.unreadEvaluator()(entry.session.id, entry.session.updatedAt)
        if unread {
            SessionSeenStore.markSeen(entry.session.id)
        } else {
            SessionSeenStore.markUnread(entry.session.id, updatedAt: entry.session.updatedAt)
        }
        renderSidebar()
    }

    /// The next part of the window in the round, leaving out the ones that are not on it.
    func nextPane(after pane: Pane, by delta: Int) -> Pane {
        let all = Pane.allCases.filter { $0 == pane || isOnWindow($0) }
        let index = (all.firstIndex(of: pane) ?? 0) + delta
        return all[(index % all.count + all.count) % all.count]
    }

    private func isOnWindow(_ pane: Pane) -> Bool {
        switch pane {
        case .chats: return paneShown(.sidebar)
        case .transcript: return true
        case .files: return false
        case .terminal: return paneShown(.terminal)
        }
    }

    func focus(_ pane: Pane) {
        focused = pane
        if pane != .transcript { activePane.dismissCompletion() }
        switch pane {
        case .chats:
            if !ClosablePane.sidebar.isShown { togglePane(.sidebar) }
            if let sidebarScroller { gtk_widget_grab_focus(sidebarScroller) }
            revealCursorRow()
        case .transcript:
            followTerminal()
            if Preferences.vimComposer { activePane.leaveComposer() } else { activePane.focusTranscript() }
        case .files: return
        case .terminal:
            if ClosablePane.terminal.isShown { terminal.takeFocus() } else { togglePane(.terminal) }
        }
    }
}
