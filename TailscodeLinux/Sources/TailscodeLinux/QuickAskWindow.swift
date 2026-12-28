import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The quick-ask surface, drawn as a palette: a borderless card that arrives over whatever was in
/// front, the question as its largest thing, and everything else in the order a hand reaches for
/// it. Under the question one quiet row names where it goes — the machine, the model at its level,
/// what can be handed over — and changes any of it in one press; under that, the list: what was just
/// copied with what can be done with it, the person's actions, what is waiting for later, and what
/// was asked here before, walked with the arrows and run with Enter, the first nine on
/// `alt+1…9`. Typing turns the list into a row of verbs for the words typed (`alt+1…3` hands them
/// to an action), and the foot of the card says, in one line of keys, what the keys do for the box
/// as it is now. Enter is still the whole ceremony: the words and anything attached go out as a new
/// conversation with no project on the machine named in the chip, and the card stays only long
/// enough for that machine to answer, so a failed mint keeps the question in hand.
///
/// The window is built once and kept: closing puts it away (`standby`) and the next summon brings
/// it back with what that summon knows (`arrive`), so a chord costs a frame rather than a window.
final class QuickAskWindow: @unchecked Sendable {
    nonisolated(unsafe) static var open: QuickAskWindow?
    /// The window while it is put away, built and styled, waiting for the next summon.
    nonisolated(unsafe) static var standby: QuickAskWindow?

    var servers: [ConnectionProfile]
    /// What each machine's agent takes as an effort level, read where a backend could be asked:
    /// this window holds profiles rather than connections, and a level it cannot offer honestly
    /// is one it must not offer at all.
    var agentEfforts: [String: [String]]
    /// Which machines resolve their own slash words out of the prompt text. Read where a backend
    /// could be asked, for the same reason the effort levels are: this window holds profiles rather
    /// than connections, and the grammar belongs to the server the question is aimed at.
    var promptTextGrammar: [String: Bool]
    /// What the aimed server can be told to do. Answered from what it last published so the first
    /// keystroke is never blank, and corrected by a fetch behind it.
    var commands: [AgentCommand] = []
    var recents: [SessionEntry]
    var catalogWatch: Task<Void, Never>?
    var targetIndex: Int
    var reachability: [String: Bool] = [:]
    var shortcuts = ShortcutSet.load()
    var onAsk:
        @Sendable (String, QuickAskSend, [PendingAttachment], @escaping @Sendable (NewChatFailure?)
            -> Void) -> Void
    var onResume: @Sendable (SessionEntry) -> Void
    var onAskParty: @Sendable (QuickAskPartySend, @escaping @Sendable (NewChatFailure?) -> Void) -> Void
    /// The aim an action moved for one question, put back once the question has left.
    var hold: QuickAskAimHold?
    /// An action part way through fetching what its template names.
    var gathering: QuickAskGathering?

    let window: UnsafeMutablePointer<GtkWidget>
    /// Where the card stands and how big it is, and the gestures that change either.
    var stage: QuickAskStage!
    let editor: PromptEditor
    let target: UnsafeMutablePointer<GtkWidget>
    let dial: DialPill
    let attach: UnsafeMutablePointer<GtkWidget>
    let screenChip: UnsafeMutablePointer<GtkWidget>
    let terminalChip: UnsafeMutablePointer<GtkWidget>
    let send: UnsafeMutablePointer<GtkWidget>
    let chips: UnsafeMutablePointer<GtkWidget>
    let body: UnsafeMutablePointer<GtkWidget>
    /// What the list and the shell's drawer share: the drawer rises over the list rather than
    /// moving it, so the question and its foot of keys stay exactly where they were.
    let terminalWell: UnsafeMutablePointer<GtkWidget>
    let terminal: QuickAskTerminalDrawer
    let starters: UnsafeMutablePointer<GtkWidget>
    let hint: UnsafeMutablePointer<GtkWidget>
    let footKeys: UnsafeMutablePointer<GtkWidget>
    let chord: UnsafeMutablePointer<GtkWidget>
    var menuItems: [QuickAskMenuItem] = []
    var menuRows: [UnsafeMutablePointer<GtkWidget>] = []
    /// The list as drawn for each state of the box on each machine, kept so going back to one costs
    /// nothing.
    var starterPages: [StarterPage.Key: StarterPage] = [:]
    /// The keys the foot was last drawn with, so a redraw that says the same thing builds nothing.
    var footShown: [QuickAskFooter.Key] = []
    var menuCursor = QuickAskMenuCursor()
    /// Whether the list was last drawn for a typed box, so it is redrawn as the verbs only when
    /// the box crosses between empty and not, never on every keystroke.
    var typingShown: Bool?
    let vimBadge = Gtk.label("", css: "vim-badge", selectable: false)
    var attachments: [PendingAttachment] = []
    var clipChips: [ClipChip] = []
    var heldBackend: (id: String, backend: any CodingAgentBackend)?
    var offered: [QuickAskStarter] = []
    /// What the clipboard held the last time it was read, kept whole so an errand pastes exactly
    /// what the card showed.
    var copiedOffer: ClipboardOffer?
    var copied: QuickAskCopied?
    /// The lines a digit picks, in digit order.
    var picks: [QuickAskMenuItem] = []
    var pastedImageCount = 0
    var asking = false
    var summonWatch: NSObjectProtocol?
    var actionsWatch: NSObjectProtocol?
    var laterWatch: NSObjectProtocol?
    var completion: SlashPopover?
    /// Which summon the window is serving. A mint answers long after its Enter, and the window it
    /// answers may by then have been put away and brought back for another question.
    var visit = 0
    /// The engine a new window dictates with: the demo world's scripted one, or the real one.
    nonisolated(unsafe) static var dictationDemo: (demo: Bool, wordDelay: TimeInterval) = (DemoMode.isActive, 0.22)
    lazy var dictation = PaneDictation(
        host: self, demo: Self.dictationDemo.demo, demoWordDelay: Self.dictationDemo.wordDelay)

    /// - Parameter onAsk: mints the conversation on the chosen server and answers with nothing
    ///   when it worked, or with the reason it did not; the words and their attachments travel
    ///   with the mint, so the caller owns getting them sent once the chat exists.
    /// - Parameter onResume: opens a question already asked on this machine rather than asking a
    ///   new one.
    /// - Parameter onAskParty: mints one conversation per party slot and opens them side by side.
    static func present(
        servers: [ConnectionProfile], agentEfforts: [String: [String]] = [:],
        promptTextGrammar: [String: Bool] = [:],
        preferredServer: String?, recents: [SessionEntry],
        parent: UnsafeMutablePointer<GtkWidget>?,
        onAsk: @escaping @Sendable (
            String, QuickAskSend, [PendingAttachment], @escaping @Sendable (NewChatFailure?) -> Void
        ) -> Void,
        onResume: @escaping @Sendable (SessionEntry) -> Void,
        onAskParty: @escaping @Sendable (
            QuickAskPartySend, @escaping @Sendable (NewChatFailure?) -> Void
        ) -> Void
    ) {
        present(
            QuickAskSetup(
                servers: servers, agentEfforts: agentEfforts, promptTextGrammar: promptTextGrammar,
                preferredServer: preferredServer, recents: recents, parent: parent, onAsk: onAsk,
                onResume: onResume, onAskParty: onAskParty))
    }

    static func present(_ setup: QuickAskSetup) {
        guard !setup.servers.isEmpty else { return }
        open?.close()
        let window = standby ?? QuickAskWindow(setup)
        standby = nil
        open = window
        window.arrive(setup)
    }

    /// Builds the window ahead of the first summon and keeps it out of sight, so the first chord
    /// after the app starts costs what every later one does.
    static func prepare(_ setup: QuickAskSetup) {
        guard open == nil, standby == nil, !setup.servers.isEmpty else { return }
        let window = QuickAskWindow(setup)
        window.stage.settle()
        standby = window
        AppLog.write(.ui, "ASK prepared")
    }

    private init(_ setup: QuickAskSetup) {
        servers = setup.servers
        onAskParty = setup.onAskParty
        agentEfforts = setup.agentEfforts
        promptTextGrammar = setup.promptTextGrammar
        recents = setup.recents
        onAsk = setup.onAsk
        onResume = setup.onResume
        targetIndex = Self.aim(setup)
        let parent = setup.parent

        window = gtk_window_new()!
        gtk_window_set_title(ptr(window), Localized.text("Quick ask"))
        Gtk.addClass(window, "qa-window")

        editor = PromptEditor(css: "ask-entry", placeholder: Localized.text("Ask anything…"))
        Gtk.addClass(editor.widget, "qa-input")
        hint = Gtk.label("", css: "qa-status", wrap: true, selectable: false)
        gtk_label_set_xalign(op(hint), 0)
        gtk_widget_set_visible(hint, 0)
        target = Gtk.menuButton("", css: ["flat", "qa-chip", "qa-machine"]) {
            QuickAskWindow.open?.serverRows() ?? []
        }
        dial = DialPill(
            css: ["flat", "ask-dial"],
            dial: ModelDialPopover(
                makeState: {
                    QuickAskWindow.open?.dialState()
                        ?? ModelDialState(
                            sources: [], selected: nil, effort: nil, options: [], modelWord: "")
                },
                onPick: { pick, effort, notice in
                    Gtk.onMain { QuickAskWindow.open?.pick(pick, effort: effort, notice: notice) }
                },
                onEffort: { level in
                    Gtk.onMain {
                        guard let open = QuickAskWindow.open else { return }
                        open.setEffort(level, on: open.targetServer.id, refocus: false)
                    }
                },
                onOpenCatalog: { Gtk.onMain { QuickAskWindow.open?.chooseModel() } }),
            party: Self.makePartyPopover()
        ) { delta in
            QuickAskWindow.open?.stepEffort(by: delta)
        }
        dial.onRestate = { QuickAskWindow.open?.refreshTarget() }
        attach = Gtk.button(Localized.text("📎 Attach"), css: ["flat", "qa-chip"]) {
            Gtk.onMain { QuickAskWindow.open?.pickAttachments() }
        }
        screenChip = Gtk.button(Localized.text("⬚ Screen"), css: ["flat", "qa-chip"]) {
            Gtk.onMain { QuickAskWindow.open?.grabScreen() }
        }
        terminalChip = Gtk.button("❯ " + QuickAskTerminal.chip, css: ["flat", "qa-chip"]) {
            Gtk.onMain { QuickAskWindow.open?.toggleTerminal() }
        }
        Tip.set(terminalChip, QuickAskTerminal.usage)
        target.answers(to: "tab", .always)
        dial.button.answers(to: "alt+m", .always)
        attach.answers(to: "alt+a", .always)
        screenChip.answers(to: "alt+s", .always)
        terminalChip.wears("pane.terminal")
        send = Gtk.button("↵", css: ["flat", "ask-send", "qa-send"]) {
            Gtk.onMain { QuickAskWindow.open?.submit() }
        }
        gtk_widget_set_valign(send, GTK_ALIGN_START)
        Tip.set(send, Localized.text("Send"))
        chips = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        starters = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        Gtk.addClass(starters, "qa-list")
        body = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(body), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(body, 1)
        gtk_scrolled_window_set_child(op(body), starters)
        Gtk.addClass(body, "qa-body")
        terminalWell = gtk_overlay_new()!
        gtk_overlay_set_child(op(terminalWell), body)
        gtk_widget_set_vexpand(terminalWell, 1)
        terminal = QuickAskTerminalDrawer()
        terminal.onClose = { Gtk.onMain { QuickAskWindow.open?.lowerTerminal() } }
        gtk_overlay_add_overlay(op(terminalWell), terminal.revealer)
        Gtk.onNotify(UnsafeMutableRawPointer(terminalWell), property: "height") {
            Gtk.onMain { QuickAskWindow.open?.fitTerminal() }
        }
        footKeys = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 14)
        chord = Gtk.label("", css: "qa-foot-word", selectable: false)

        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(card, "qa-card")

        let caret = Gtk.label("›", css: "qa-caret", selectable: false)
        gtk_widget_set_valign(caret, GTK_ALIGN_START)
        gtk_widget_set_visible(vimBadge, 0)
        gtk_label_set_ellipsize(op(vimBadge), PANGO_ELLIPSIZE_NONE)
        let field = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        Gtk.addClass(field, "qa-field")
        gtk_box_append(ptr(field), caret)
        gtk_widget_set_hexpand(editor.widget, 1)
        gtk_box_append(ptr(field), editor.widget)
        Gtk.addClass(dictation.chip, "qa-mic")
        gtk_widget_set_valign(dictation.chip, GTK_ALIGN_START)
        dictation.compact = true
        gtk_box_append(ptr(field), dictation.chip)
        gtk_box_append(ptr(field), send)
        let frame = gtk_overlay_new()!
        gtk_overlay_set_child(op(frame), WindowSway.hold(field))
        editor.wearAura(on: frame)

        let aim = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.addClass(aim, "qa-aim")
        for chip in [target, dial.button, attach, screenChip] {
            gtk_box_append(ptr(aim), chip)
        }
        let slack = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(slack, 1)
        gtk_box_append(ptr(aim), slack)
        gtk_widget_set_valign(terminalChip, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(aim), terminalChip)
        gtk_widget_set_valign(vimBadge, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(aim), vimBadge)

        let head = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        Gtk.addClass(head, "qa-head")
        gtk_box_append(ptr(head), frame)
        gtk_box_append(ptr(head), aim)
        gtk_box_append(ptr(head), chips)
        gtk_box_append(ptr(head), hint)

        let foot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        Gtk.addClass(foot, "qa-foot")
        let keysRoom = Gtk.shrinkable(footKeys)
        gtk_widget_set_hexpand(keysRoom, 1)
        gtk_box_append(ptr(foot), keysRoom)
        gtk_box_append(ptr(foot), chord)

        gtk_box_append(ptr(card), head)
        gtk_box_append(ptr(card), terminalWell)
        gtk_box_append(ptr(card), foot)
        editor.carryModeOn(field)
        stage = QuickAskStage(window: window, card: card, parent: parent)
        stage.onBackdrop = { Gtk.onMain { QuickAskWindow.open?.close() } }
        stage.anchor = caret
        stage.onReady = { Gtk.onMain { QuickAskWindow.open?.editor.focus() } }

        let completion = SlashPopover(anchor: field)
        completion.hasProject = false
        completion.onPick = { [weak self] command in
            Gtk.onMain { [weak self] in self?.acceptSlashCommand(command) }
        }
        self.completion = completion

        /// The whole surface takes a drop, not a button on it: something dragged out of a file
        /// manager is a question about that thing, and aiming it at a paperclip is not a gesture
        /// anybody should have to make.
        Gtk.acceptFileDrops(on: card) { [weak self] paths in
            Gtk.onMain { [weak self] in self?.take(paths: paths) }
        }

        wireVim()
        editor.onChanged = { [weak self] in
            guard let self else { return }
            AskTimer.edit(in: self.window) {
                self.clearHint()
                self.releaseHoldIfEmptied()
                self.stashDraft()
                self.refreshStarterVisibility()
                self.refreshSend()
                self.refreshAura()
                self.updateSlashCompletion()
                self.renderTyping()
            }
        }
        Gtk.onKeyRelease(window) { [weak self] keyval, _ in
            Gtk.onMain { [weak self] in
                guard let self, !self.terminal.ownsFocus(in: self.window) else { return }
                self.dictation.keyReleased(keyval: keyval)
            }
        }
        Gtk.onKey(window) { [weak self] keyval, state in
            guard let self else { return false }
            if self.terminal.ownsFocus(in: self.window) {
                if self.terminalChord(keyval: keyval, state: state, context: .terminal) {
                    self.toggleTerminal()
                    return true
                }
                return false
            }
            if self.terminalChord(keyval: keyval, state: state, context: .insert) {
                self.toggleTerminal()
                return true
            }
            if self.handleDictationKey(keyval: keyval, state: state) { return true }
            let control = state & KeyChord.controlMask != 0
            let shift = state & Keymap.shift != 0
            if keyval == Keymap.escape, self.completion?.isShown == true {
                self.completion?.dismiss()
                if !self.editor.hasVim { return true }
            }
            if self.completion?.offers == true {
                if keyval == Keymap.down || (control && keyval == UInt32(UnicodeScalar("n").value)) {
                    Gtk.onMain { [weak self] in self?.completion?.move(by: 1) }
                    return true
                }
                if keyval == Keymap.up || keyval == Keymap.shiftTab || (control && keyval == UInt32(UnicodeScalar("p").value)) {
                    Gtk.onMain { [weak self] in self?.completion?.move(by: -1) }
                    return true
                }
                if keyval == Keymap.tab {
                    Gtk.onMain { [weak self] in
                        guard let self, let command = self.completion?.selected else { return }
                        self.acceptSlashCommand(command)
                    }
                    return true
                }
            }
            if state & KeyChord.altMask == 0, !self.asking {
                let down = keyval == Keymap.down || (control && keyval == UInt32(UnicodeScalar("n").value))
                let up = keyval == Keymap.up || (control && keyval == UInt32(UnicodeScalar("p").value))
                if (down || up), self.walksList(down: down) {
                    Gtk.onMain { [weak self] in self?.moveSelection(by: down ? 1 : -1) }
                    return true
                }
                let isReturn = keyval == Keymap.enter || keyval == Keymap.keypadEnter
                if isReturn, self.menuCursor.index != nil {
                    Gtk.onMain { [weak self] in self?.runSelected() }
                    return true
                }
                if keyval == Keymap.escape, self.menuCursor.index != nil {
                    Gtk.onMain { [weak self] in self?.clearSelection() }
                    return true
                }
            }
            if let claimed = self.vimKey(keyval: keyval, state: state) { return claimed }
            if keyval == Keymap.escape {
                self.escape()
                return true
            }
            if keyval == Keymap.tab || keyval == Keymap.shiftTab, !control {
                Gtk.onMain { [weak self] in self?.cycleTarget(by: shift || keyval == Keymap.shiftTab ? -1 : 1) }
                return true
            }
            if control, keyval == UInt32(UnicodeScalar("v").value) {
                Gtk.onMain { [weak self] in self?.pasteFromClipboard() }
                return true
            }
            if control, state & KeyChord.altMask == 0, keyval == UInt32(UnicodeScalar("s").value) {
                Gtk.onMain { [weak self] in self?.saveAsAction() }
                return true
            }
            /// Return is the send unless the settings say otherwise, and shift always writes the
            /// line break — the same bargain the chat's own box makes, so a question with a
            /// paragraph in it is typed the way a prompt is.
            let isReturn = keyval == Keymap.enter || keyval == Keymap.keypadEnter
            if isReturn, state & KeyChord.altMask != 0, !control {
                Gtk.onMain { [weak self] in self?.submitToParty() }
                return true
            }
            if isReturn, !shift, Preferences.sendOnReturn || control {
                Gtk.onMain { [weak self] in self?.submit() }
                return true
            }
            if isReturn { return false }
            if let party = self.partyAction(keyval: keyval, state: state) {
                Gtk.onMain { [weak self] in self?.perform(party: party) }
                return true
            }
            if control, state & KeyChord.altMask != 0, keyval == Keymap.up {
                Gtk.onMain { [weak self] in self?.stepEffort(by: 1) }
                return true
            }
            if control, state & KeyChord.altMask != 0, keyval == Keymap.down {
                Gtk.onMain { [weak self] in self?.stepEffort(by: -1) }
                return true
            }
            guard state & KeyChord.altMask != 0 else { return false }
            if keyval == UInt32(UnicodeScalar("m").value)
                || keyval == UInt32(UnicodeScalar("e").value)
            {
                Gtk.onMain { [weak self] in self?.dial.openDial() }
                return true
            }
            if keyval == UInt32(UnicodeScalar("a").value) {
                Gtk.onMain { [weak self] in self?.pickAttachments() }
                return true
            }
            if keyval == UInt32(UnicodeScalar("v").value) {
                Gtk.onMain { [weak self] in self?.pasteFromClipboard() }
                return true
            }
            if keyval == UInt32(UnicodeScalar("s").value) {
                Gtk.onMain { [weak self] in self?.grabScreen() }
                return true
            }
            if keyval == UInt32(UnicodeScalar("l").value) {
                Gtk.onMain { [weak self] in self?.offerLater() }
                return true
            }
            guard let digit = Keymap.digit(keyval), digit > 0, digit <= self.picks.count else {
                return false
            }
            Gtk.onMain { [weak self] in self?.pick(at: digit - 1) }
            return true
        }
        Gtk.connect(UnsafeMutableRawPointer(window), "destroy") { [weak self] in
            self?.dictation.shutdown()
            if let self, QuickAskWindow.open === self { QuickAskWindow.open = nil }
        }
        /// A Wayland clipboard answers only a window that has the keyboard, and the chord that
        /// opened this one often arrives a frame before the compositor hands it over, so the
        /// clipboard is read again the moment the window is the active one.
        Gtk.onNotify(UnsafeMutableRawPointer(window), property: "is-active") {
            Gtk.onMain {
                guard let open = QuickAskWindow.open, gtk_window_is_active(ptr(open.window)) != 0
                else { return }
                open.readCopied()
            }
        }

        refreshTarget()
    }

    private static func aim(_ setup: QuickAskSetup) -> Int {
        let aimed = QuickAskDefaults.target(
            among: setup.servers.map(\.id), fallback: setup.preferredServer)
        return setup.servers.firstIndex { $0.id == aimed } ?? 0
    }

    /// Brings the window up for one summon, with what that summon knows: the machines, the chats
    /// it can reopen, what sending does, the draft filed under the machine it aims at, and whatever
    /// was copied since it was last open.
    func arrive(_ setup: QuickAskSetup) {
        visit += 1
        servers = setup.servers
        agentEfforts = setup.agentEfforts
        promptTextGrammar = setup.promptTextGrammar
        recents = setup.recents
        onAsk = setup.onAsk
        onResume = setup.onResume
        onAskParty = setup.onAskParty
        targetIndex = Self.aim(setup)
        stage.show()
        shortcuts = ShortcutSet.load()
        watch()
        restoreDraft()
        refreshTarget()
        readCopied()
        watchCatalog()
        loadCommands()
        AskTimer.note("arrived")
        AppLog.write(.ui, "ASK shown target=\(servers[targetIndex].name)")
    }

    /// What changes elsewhere while the window is up and redraws it: the waiting questions, the
    /// person's actions, and the chord the desktop granted.
    func watch() {
        laterWatch = NotificationCenter.default.addObserver(
            forName: QuickAskLaterStore.didChange, object: nil, queue: nil
        ) { _ in
            Gtk.onMain {
                guard let open = QuickAskWindow.open, !open.asking else { return }
                open.renderStarters()
            }
        }
        actionsWatch = NotificationCenter.default.addObserver(
            forName: QuickAskActions.didChange, object: nil, queue: nil
        ) { _ in
            Gtk.onMain { QuickAskWindow.open?.renderStarters() }
        }

        /// The desktop answers about the chord seconds after the app starts, which is often after
        /// this window has already been opened by that very chord.
        summonWatch = NotificationCenter.default.addObserver(
            forName: Summon.didChange, object: nil, queue: nil
        ) { _ in
            Gtk.onMain { QuickAskWindow.open?.renderFooter() }
        }
    }

    lazy var effortVoice = EffortVoice { [weak self] words in
        Gtk.onMain { [weak self] in self?.announceEffort(words) }
    }
}

/// What one summon hands the quick ask: the machines it can ask and what each takes, the chats it
/// can reopen, the window it is asked over, and what sending, reopening and asking the party do.
struct QuickAskSetup {
    var servers: [ConnectionProfile]
    var agentEfforts: [String: [String]] = [:]
    var promptTextGrammar: [String: Bool] = [:]
    var preferredServer: String?
    var recents: [SessionEntry]
    var parent: UnsafeMutablePointer<GtkWidget>?
    var onAsk:
        @Sendable (String, QuickAskSend, [PendingAttachment], @escaping @Sendable (NewChatFailure?) -> Void)
            -> Void
    var onResume: @Sendable (SessionEntry) -> Void
    var onAskParty: @Sendable (QuickAskPartySend, @escaping @Sendable (NewChatFailure?) -> Void) -> Void
}
