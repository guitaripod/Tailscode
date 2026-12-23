import AppKit
import CodingAgentKit
import TailscodeCore

/// What the main window knows about keys that a control cannot: where the keyboard is, and so which key
/// does what from there.
extension MainWindowController: KeyGuide {
    var guidedWindow: NSWindow? { window }

    var isCovered: Bool { !SheetStack.shared.conversationChordsEnabled }

    /// Whether the window's keys can be about this view: all of them while nothing lies over the chats,
    /// and only the top sheet's own once one does.
    private func isOnTop(_ view: NSView) -> Bool {
        guard view.window === window, let top = SheetStack.shared.keyOwner else { return true }
        return top.sheet.holds(view)
    }

    /// What the button that opens a paused or a small pane is known by. Return does it, which is no
    /// shortcut of its own.
    static let opensPane = "pane.open"

    private static let enter = KeyChord.canonical(keyval: Keymap.enter, state: 0)

    /// Puts letters on what can be pressed where the keyboard is.
    func showHints() {
        guard let window else { return }
        KeyLayer.shared.begin(in: window)
    }

    func toggleKeyCaps() {
        let on = !KeyLayer.shared.showsCaps
        KeyLayer.shared.showCaps(on)
        toast(on ? Localized.text("Keys shown on controls") : Localized.text("Keys hidden"))
    }

    /// The keys that would come next, or nothing between sequences.
    func pendingChordsMoved() {
        keyCard.follow(pendingChords, in: window) { [weak self] in
            guard let self else { return [] }
            return self.shortcuts.continuations(after: self.pendingChords, context: self.keyContext())
        }
    }

    /// The keys printed on a card that waits for an answer are worth reading only while they answer it.
    func keyboardMoved() {
        let writes = keyContext() != .normal || vimWithTheKeyboard != nil
        for pane in splitPanes.orderedPanes { pane.pendingStack.keysAreAway = writes }
    }

    /// Names the keys of the buttons the system makes for the toolbar, which are told apart by what they
    /// do. They are looked for again once one of them has gone, as they do when the window narrows, and
    /// then at most once a second. In any other window it is the buttons the system itself presses.
    @discardableResult
    func dresses(_ window: NSWindow) -> TimeInterval? {
        guard window === self.window else { return KeyedButtons.dress(window) }
        let keys: [Selector: String] = [
            #selector(toolbarToggleSidebar): "pane.sidebar", #selector(toolbarNewChat): "chat.new",
            #selector(toolbarToggleTerminal): "pane.terminal", #selector(toolbarServers): "app.servers",
        ]
        ToolbarKeys.dress(window, buttons: keys.count + 1) { button in
            if (button as? NSPopUpButton)?.menu === actionsMenu { return .shortcut("chat.actions") }
            return button.action.flatMap { keys[$0] }.map(KeyTag.shortcut)
        }
        return nil
    }

    /// The key that does what this control does, from where the keyboard is now. A pane that is not the
    /// focused one wears none, because a key acts on the one that is.
    func cap(on view: NSView, for tag: KeyTag) -> String? {
        if !tag.isTheApps, let studio = StudioWorkspaceView.around(view), !studio.hasTheKeys { return nil }
        switch tag {
        case .command(let written): return isOnTop(view) ? written : nil
        case .equivalent: return KeyedButtons.cap(on: view)
        case .key(let key): return works(key, on: view) ? key.chord.display : nil
        case .shortcut(let id):
            if let ask = view.window as? QuickAskPanel { return keyInAsk(id, ask).map(KeySpec.display) }
            guard view.window === window, !isCovered, !keyCard.isUp,
                !isInAnotherPane(view)
            else { return nil }
            if id == Self.opensPane {
                return activeWantsOpening && focused == .transcript && keyContext() == .normal ? Self.enter?.display : nil
            }
            return keyLegends.cap(for: id, from: ground, keys: shortcuts, held: { MainMenu.heldKey(for: id) }) {
                reaches($0, id: id)
            }
        }
    }

    /// The key hover help teaches for a control: the one that works from here, and where none does, the
    /// one that works once the keyboard is out of the box.
    func keyInHelp(on view: NSView, for tag: KeyTag) -> String? {
        switch tag {
        case .command(let written): return written
        case .equivalent: return KeyedButtons.written(on: view)
        case .key(let key): return key.chord.spelled(on: .here)
        case .shortcut(let id):
            if let ask = view.window as? QuickAskPanel { return keyInAsk(id, ask).map(Self.spelled) }
            guard !isInAnotherPane(view) else { return nil }
            if id == Self.opensPane { return Self.enter?.spelled(on: .here) }
            return KeyLegends.choose(
                shortcuts.quickest(id) { reaches($0, id: id) }, Self.spelled, held: { MainMenu.heldKey(for: id) })
                ?? shortcuts.spelled(id, on: .here)
        }
    }

    private static func spelled(_ chords: [KeyChord]) -> String {
        chords.map { $0.spelled(on: .here) }.joined(separator: " ")
    }

    /// Whether a key of a control's own surface does what the control does now. A sheet over the window
    /// has the keyboard to itself, and a pane only while it is the focused one. For as long as Tab stands
    /// on something, Return and Space press that and the arrows go on from it.
    private func works(_ key: SurfaceKey, on view: NSView) -> Bool {
        guard let window = view.window, isOnTop(view) else { return false }
        if window === self.window, !isCovered {
            guard !keyCard.isUp, focused == .transcript, !isInAnotherPane(view), pendingChords.isEmpty else { return false }
        }
        if let ask = window as? QuickAskPanel, !ask.hears(key) { return false }
        if let taken = KeyLayer.shared.takes(key.chord, in: window) { return taken === view }
        guard KeyLayer.types(in: window) else { return key.works(typesHere: false, typesElsewhere: false) }
        let isHere = KeyLayer.holder(in: window)?.keySurface === view.keySurface
        return key.works(typesHere: isHere, typesElsewhere: !isHere, hasWords: KeyLayer.escapeLeavesWords(in: window))
    }

    /// The key of one of the app's shortcuts that quick ask answers as well. Words are typed there, so
    /// only one held with Control or Option gets through.
    private func keyInAsk(_ id: String, _ ask: QuickAskPanel) -> [KeyChord]? {
        guard let action = ShortcutRegistry.definition(id)?.action else { return nil }
        return shortcuts.quickest(id) { chords in
            chords.count == 1 && chords.allSatisfy { $0.control || $0.alt }
                && shortcuts.leads(chords, to: action, context: ask.keyContext)
        }
    }

    /// Whether a control belongs to a pane other than the focused one, which no key acts on.
    private func isInAnotherPane(_ view: NSView) -> Bool {
        let active = transcript
        return splitPanes.orderedPanes.contains { pane in
            guard pane !== active, pane.isViewLoaded else { return false }
            return view.isDescendant(of: (splitPanes as? TileHost)?.shell(of: pane) ?? pane.view)
        }
    }

    /// Everything about where the keyboard is that changes what a key does.
    private var ground: KeyLegends.Ground {
        KeyLegends.Ground(
            context: keyContext(), vim: vimWithTheKeyboard?.mode, awaiting: awaitsApproval,
            claims: focused == .transcript ? transcript.claimsKind : "", keys: shortcutsRead)
    }

    private var awaitsApproval: Bool { transcript.currentState?.pendingPermissions.isEmpty == false }

    private func reaches(_ chords: [KeyChord], id: String) -> Bool {
        guard let action = ShortcutRegistry.definition(id)?.action else { return false }
        if let vim = vimWithTheKeyboard { return vim.leads(chords, to: action, keys: shortcuts) }
        let context = keyContext()
        if focused == .transcript, let first = chords.first, transcript.claims(first, typing: context == .insert) {
            return false
        }
        return shortcuts.leads(
            chords, to: action, context: context, awaitingApproval: context == .normal && awaitsApproval)
    }

    /// The first nine chats wear the number that opens them, and the agents in the Colosseum the one
    /// that looks closer at them.
    func numbered(in window: NSWindow) -> [(view: NSView, frame: NSRect, tag: KeyTag)] {
        guard window === self.window else { return colosseum?.numberedAgents(in: window) ?? [] }
        return sidebarShown && !isCovered ? sidebar.numberedRows : []
    }

    /// The messages in sight. What can be done to one shows only while a pointer rests on it, so a hand
    /// on the keys gets the same verbs as a menu.
    func extras(in window: NSWindow) -> [KeyTarget] {
        guard window === self.window, !isCovered else { return [] }
        return splitPanes.orderedPanes.flatMap { $0.messagesInSight(in: window) }
    }
}

/// A pane that is paused, or too small to show its chat, opened with a key.
extension MainWindowController {
    /// Whether the focused pane has something other than its chat to show, which Return changes.
    var activeWantsOpening: Bool {
        parkedBindings[splitPanes.layout.focusedPane] != nil || splitPanes.activeIsParked || activeIsFolded
    }

    private var activeIsFolded: Bool {
        guard let tiles = splitPanes as? TileHost, tiles.layout.zoomedPane == nil else { return false }
        return tiles.shell(of: transcript)?.face == .glance
    }

    /// Return in such a pane opens it as a press does. Whether that was what the key was for.
    func opensFoldedPane(_ chord: KeyChord) -> Bool {
        guard chord == Self.enter, focused == .transcript, pendingChords.isEmpty, keyContext() == .normal else { return false }
        return openFoldedPane()
    }

    @discardableResult
    func openFoldedPane() -> Bool {
        guard activeWantsOpening else { return false }
        let id = splitPanes.layout.focusedPane
        if parkedBindings[id] != nil {
            wakeParked(id)
        } else if splitPanes.activeIsParked {
            splitPanes.toggleParkActive()
        } else {
            splitPanes.zoomActive()
        }
        return true
    }
}
