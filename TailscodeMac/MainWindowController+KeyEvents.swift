import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension MainWindowController {
    /// One local monitor is the whole engine: ⌘ chords fall through to the menu bar (the adapter
    /// returns nil for them on purpose), text fields keep their letters, and everything else goes
    /// through the shared registry exactly like Linux `installKeymap`.
    func installKeyMonitor() {
        keyMonitor = EventLine.add(.keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            guard self.isCovered else { return self.handle(event) }
            return self.showsKeysOnTop(event) ? nil : event
        }
        releaseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyUp, .flagsChanged]) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            let keyCode: UInt16? = event.type == .keyUp ? event.keyCode : nil
            for pane in self.splitPanes.orderedPanes {
                pane.composer.dictation.keyReleased(keyCode: keyCode, flags: event.modifierFlags)
            }
            return event
        }
    }

    /// The keys that show keys work over a sheet too, where nothing is being typed and the sheet, which
    /// is asked first, had no use for them.
    private func showsKeysOnTop(_ event: NSEvent) -> Bool {
        guard let window, let chord = MacKeys.chord(for: event) else { return false }
        return KeyLayer.shared.showsKeys(chord, in: window)
    }

    /// The pointer's own claim on the keyboard: a local monitor sees every button going down
    /// before AppKit dispatches it, so whatever was pressed becomes the focused pane and the
    /// keyboard's region *first* — a band chip, a permission card or a pill in a background pane
    /// then acts on its own conversation instead of on whichever pane the eye had left behind.
    /// The event is returned untouched: the click keeps its ordinary meaning and first responder
    /// lands exactly where the press put it.
    func installMouseMonitor() {
        mouseMonitor = EventLine.add([.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            if self?.takesTrailButton(event) == true { return nil }
            self?.pressLanded(event)
            return event
        }
    }

    private func pressLanded(_ event: NSEvent) {
        guard let window = event.window else { return }
        pressLands(at: event.locationInWindow, in: window)
    }

    /// Something is pressed at a point of the window, by a hand on the mouse or by a key that presses
    /// what is there. A sequence of keys that was under way ends with it: the hand has gone elsewhere.
    func pressLands(at point: NSPoint, in pressed: NSWindow) {
        pendingChords = []
        guard pressed === window, !isCovered else { return }
        if let banner = restoreBanner, banner.bounds.contains(banner.convert(point, from: nil)) {
            return
        }
        if let pane = splitPanes.pane(atWindowPoint: point) {
            regionPressed(.transcript)
            splitPanes.focus(pane, grabKeyboard: false)
            if let paneID = splitPanes.id(of: pane) { wakeParked(paneID) }
            return
        }
        if contains(sidebar, point) {
            regionPressed(.chats)
        } else if terminalPressed(point) {
            regionPressed(.terminal)
        }
    }

    /// Pressing in a region is what makes it the keyboard's region, so Tab cycles from where the
    /// hand actually is. Only the region moves — the press keeps whatever it was going to do, and
    /// nothing is made first responder that the click did not already choose.
    private func regionPressed(_ pane: Pane) {
        guard focused != pane else { return }
        focused = pane
        if pane != .transcript { transcript.composer.dismissCompletion() }
    }

    private func contains(_ controller: NSViewController, _ windowPoint: NSPoint) -> Bool {
        guard controller.isViewLoaded, controller.view.window != nil,
            !controller.view.isHiddenOrHasHiddenAncestor
        else { return false }
        let local = controller.view.convert(windowPoint, from: nil)
        return NSMouseInRect(local, controller.view.bounds, controller.view.isFlipped)
    }

    /// The terminal follows the conversation in focus to its machine and its folder. The shell
    /// is the server's, so this is the same in every copy of the app.
    func retargetTerminal(to entry: SessionEntry, backend: (any CodingAgentBackend)?) {
        terminalPane.show(
            profileID: entry.profileID, server: entry.profileName, backend: backend,
            directory: entry.session.directory, sessionID: entry.session.id)
    }

    private func terminalPressed(_ windowPoint: NSPoint) -> Bool {
        terminalItem?.isCollapsed == false && contains(terminalPane, windowPoint)
    }

    var terminalHasFocus: Bool {
        terminalPane.ownsFocus(in: window)
    }

    /// The last thing the app does before it goes: the terminal lets go of its shells, which stay
    /// running on their machines, and the chat list's cache — written a few seconds behind the
    /// listing so a busy turn does not write it on every status — is written now, because the few
    /// seconds may never come.
    func prepareToQuit() {
        terminalPane.leaveAll()
        MacVoiceCallGate.shared.prepareToQuit()
        Task { await DictationDesk.shared.finishAny() }
        SessionListCache.flushPendingSave()
        splitPanes.flushPersistence()
        Seatbelts.shared.finish(panes: splitPanes.paneCount)
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        lastKeyCode = event.keyCode
        lastKeyval = MacKeys.keyval(for: event) ?? 0
        if splitPanes.orderedPanes.contains(where: { $0.composer.dictation.handleKey(event) }) { return nil }
        if pendingChords.isEmpty, pressesItself(window?.firstResponder), [49, 36, 76].contains(event.keyCode) {
            return event
        }
        if window?.firstResponder is LinkRailPlateView, [36, 49, 76, 125, 126, 53].contains(event.keyCode) {
            return event
        }
        if let taker = window?.firstResponder as? BrainKeyTaker, taker.takesBrainKey(event) {
            return event
        }
        if pendingChords.isEmpty, window?.firstResponder is DividerSplitView,
            DividerSplitView.dividerKey(for: event) != nil
        {
            return event
        }
        if let verdict = composerKey(event) { return verdict ? nil : event }
        if let pane = splitPanes.orderedPanes.first(where: \.pageHasFocus) {
            splitPanes.focus(pane, grabKeyboard: false)
            focused = .transcript
        }
        guard let chord = MacKeys.chord(for: event) else { return event }
        if opensFoldedPane(chord) { return nil }
        let context = keyContext()
        if context == .normal, focused == .transcript, pendingChords.isEmpty,
            transcript.handleChooserChord(chord)
        {
            return nil
        }
        #if !TAILSCODE_MAS
            if focused == .transcript, pendingChords.isEmpty,
                context == .normal || transcript.isChoosingStream,
                transcript.handleVideoChord(chord, typing: context == .insert)
            {
                return nil
            }
        #endif
        if focused == .transcript, pendingChords.isEmpty,
            let taken = transcript.handleWebChord(chord, typing: context == .insert)
        {
            return taken ? nil : event
        }
        if focused == .transcript, pendingChords.isEmpty, context == .normal,
            transcript.handlePreviewChord(chord)
        {
            return nil
        }
        let wasPending = !pendingChords.isEmpty
        switch resolve(chord, writing: MacKeys.writtenChord(for: event), in: context) {
        case .run(let action):
            pendingChords = []
            return (context == .normal ? command(action) : perform(action)) ? nil : event
        case .pending(let chords):
            pendingChords = chords
            return nil
        case .unbound:
            pendingChords = []
            return wasPending ? nil : event
        }
    }

    /// What a chord does here. Option writes the signs many keyboards have no key of their own for, so
    /// an Option chord with no meaning among commands is asked again as the sign it writes.
    private func resolve(_ chord: KeyChord, writing sign: KeyChord?, in context: KeyContext)
        -> ShortcutSet.Resolution
    {
        let isCommand = context == .normal
        let awaiting = isCommand && !(transcript.currentState?.pendingPermissions.isEmpty ?? true)
        let found = shortcuts.resolve(
            chord, context: context, pending: pendingChords, awaitingApproval: awaiting)
        guard found == .unbound, isCommand, let sign else { return found }
        return shortcuts.resolve(sign, context: context, pending: pendingChords, awaitingApproval: awaiting)
    }

    /// Whether what has the keyboard is pressed by Space and Return itself: a row that opens, a tile, a
    /// button Full Keyboard Access put in the Tab loop. The window would otherwise spend those keys on
    /// the chat list's own Space and Return.
    private func pressesItself(_ responder: NSResponder?) -> Bool {
        if responder is KeyboardPressable { return true }
        return responder is NSControl && !(responder is NSTextField) && !(responder is NSTableView)
    }

    /// Runs an action asked for by a key that was a command rather than typing. With vim on the
    /// keyboard stays with the commands wherever the action goes, so the key after it is one too.
    func command(_ action: KeyAction) -> Bool {
        isCommanding = PromptEditor.vimPreferred
        defer { isCommanding = false }
        return perform(action)
    }

    /// Where the keyboard is, as far as the table of keys is concerned. Anything that takes text — the
    /// filter field's editor, a rename sheet, a page, the box while vim types or is off — is insert; the rest
    /// of the window, words that can only be selected included, is normal. The terminal is stricter
    /// than both: a shell's own ⌃B or ⌃E is not the app's to take, so while it holds the keyboard only
    /// ⌃⇧ moves and zoom resolve, exactly like Linux.
    func keyContext() -> KeyContext {
        if terminalHasFocus { return .terminal }
        if let vim = vimWithTheKeyboard { return vim.mode.types ? .insert : .normal }
        return window.map(KeyLayer.types) == true ? .insert : .normal
    }

    /// The box with the keyboard, when vim works it.
    var vimWithTheKeyboard: VimEngine? {
        guard PromptEditor.vimPreferred else { return nil }
        return splitPanes.orderedPanes.first { $0.composer.editorHasFocus }?.composer.vim
    }
}
