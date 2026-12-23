import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What the main window knows about keys that a control cannot: where the keyboard is, and so which
/// key does what from there.
extension MainWindow {
    func installKeyLayer(in root: UnsafeMutablePointer<GtkWidget>) {
        let layer = KeyLayer.shared
        layer.shortcuts = shortcuts
        layer.legend = { [weak self] widget, id in self?.cap(on: widget, for: id) }
        layer.spoken = { [weak self] widget, id in self?.keyInHelp(on: widget, for: id) }
        layer.numbered = { [weak self] native in
            guard let self else { return [] }
            return (native == self.window && !self.isCovered ? self.numberedChats(on: native) : [])
                + ColosseumDoor.numberedAgents(on: native)
        }
        layer.extras = { [weak self] native in self?.messagesWithoutMenus(on: native) ?? [] }
        gtk_overlay_add_overlay(op(root), keyCard.widget)
        gtk_overlay_add_overlay(op(root), keySheet.widget)
        keySheet.perform = { [weak self] action in _ = self?.command(action) }
        keySheet.changeKeys = { [weak self] in self?.presentSettings(page: .keyboard) }
        guard let window else { return }
        Gtk.onNotify(UnsafeMutableRawPointer(window), property: "focus-widget") { [weak self] in self?.answersMoved() }
    }

    /// The letters printed on a card that waits for an answer turn faint while the keyboard is
    /// writing somewhere, where they would only be typed.
    private func answersMoved() {
        guard let window else { return }
        let writes = keyContext(in: window) != .normal || vimWithTheKeyboard != nil
        for pane in splitHost.orderedPanes {
            if writes { Gtk.addClass(pane.pendingBox, "keys-away") } else { Gtk.removeClass(pane.pendingBox, "keys-away") }
        }
    }

    func toggleKeySheet() {
        guard !keySheet.isUp else { return keySheet.close() }
        guard let window else { return }
        keySheet.open(KeySheet(keys: shortcuts, vim: Preferences.vimComposer, platform: .linux), in: window)
    }

    /// Puts letters on what can be pressed where the keyboard is.
    func showHints() {
        guard let window else { return }
        KeyLayer.shared.begin(in: window)
    }

    func toggleKeyCaps() {
        let on = !Preferences.showsKeys
        KeyLayer.shared.showCaps(on)
        toast(on ? Localized.text("Keys shown on controls") : Localized.text("Keys hidden"))
    }

    /// The keys that would come next, or nothing between sequences.
    func pendingChordsMoved() {
        keyCard.follow(pendingChords) { [weak self] in
            guard let self, let window = self.window else { return [] }
            return self.shortcuts.continuations(after: self.pendingChords, context: self.keyContext(in: window))
        }
    }

    /// Where the keyboard is, as far as the table of keys is concerned.
    func keyContext(in window: UnsafeMutablePointer<GtkWidget>) -> KeyContext {
        if terminal.ownsFocus(in: window) { return .terminal }
        if let vim = vimWithTheKeyboard { return vim.mode.types ? .insert : .normal }
        return Gtk.focusTakesText(window) ? .insert : .normal
    }

    /// Whether nothing in the window is being typed in, and no draft is being commanded.
    var typesNothing: Bool {
        guard let window else { return false }
        return vimWithTheKeyboard == nil && keyContext(in: window) == .normal
    }

    private var vimWithTheKeyboard: VimEngine? {
        splitHost.orderedPanes.first { $0.editor.hasVim && $0.editor.hasKeyboard }?.editor.vim
    }

    /// The key that does what this control does, from where the keyboard is now. A pane that is not
    /// the focused one wears none, because a key acts on the one that is.
    private func cap(on widget: UnsafeMutablePointer<GtkWidget>, for id: String) -> String? {
        if isBehindMenu(widget) { return nil }
        if let key = KeyLayer.shared.surfaceKey(id) { return works(key, on: widget) ? key.chord.shortCap(on: .linux) : nil }
        if let ask = askWindow(of: widget) { return keyInAsk(id, ask).map(KeySpec.display) }
        guard let window, !keySheet.isUp, !keyCard.isUp, !isCovered else { return nil }
        if isInAnotherPane(widget) { return nil }
        if id == Self.opensPane {
            guard activeWantsOpening, focused == .transcript, keyContext(in: window) == .normal else { return nil }
            return Self.enter?.shortCap(on: .linux)
        }
        return keyLegends.cap(for: id, from: ground(in: window), keys: shortcuts) { reaches($0, id: id, in: window) }
    }

    /// The key hover help teaches for a control: the one that works from here, and where none does,
    /// the one that works once the keyboard is out of the box.
    private func keyInHelp(on widget: UnsafeMutablePointer<GtkWidget>, for id: String) -> String? {
        guard let window, !isInAnotherPane(widget) else { return nil }
        if let key = KeyLayer.shared.surfaceKey(id) { return key.chord.spelled(on: .linux) }
        if let ask = askWindow(of: widget) { return keyInAsk(id, ask).map { $0.map { $0.spelled(on: .linux) }.joined(separator: " ") } }
        if id == Self.opensPane { return Self.enter?.spelled(on: .linux) }
        return shortcuts.quickest(id) { reaches($0, id: id, in: window) }
            .map { $0.map { $0.spelled(on: .linux) }.joined(separator: " ") } ?? shortcuts.spelled(id, on: .linux)
    }

    /// Whether a key of a control's own surface does what the control does now. A sheet over the
    /// window has the keyboard to itself, and a pane only while it is the focused one.
    private func works(_ key: SurfaceKey, on widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard let root = gtk_widget_get_root(widget).map({ UnsafeMutablePointer<GtkWidget>(ptr(UnsafeMutableRawPointer($0))) })
        else { return false }
        if root == window, !isCovered, tailscode_key_popover(root) == nil {
            guard !keySheet.isUp, !keyCard.isUp, focused == .transcript, !isInAnotherPane(widget),
                activePane.preview?.keysOn != true
            else { return false }
        }
        if let ask = askWindow(of: widget), !ask.hears(key) { return false }
        if key.chord == Self.enter || key.chord == Self.space, tailscode_key_enter_is_taken(widget) != 0 { return false }
        guard Gtk.focusTakesText(root), let writes = tailscode_key_focus(root) else {
            return key.works(typesHere: false, typesElsewhere: false)
        }
        let isHere = tailscode_key_same_surface(widget, writes) != 0
        return key.works(typesHere: isHere, typesElsewhere: !isHere, hasWords: tailscode_key_has_words(writes) != 0)
    }

    private func askWindow(of widget: UnsafeMutablePointer<GtkWidget>) -> QuickAskWindow? {
        guard let ask = QuickAskWindow.open, gtk_widget_is_ancestor(widget, ask.window) != 0 else { return nil }
        return ask
    }

    /// The key of one of the app's shortcuts that quick ask answers as well. Words are typed there,
    /// so only one held with Control or Alt gets through.
    private func keyInAsk(_ id: String, _ ask: QuickAskWindow) -> [KeyChord]? {
        guard let action = ShortcutRegistry.definition(id)?.action else { return nil }
        let context = ask.keyContext()
        return shortcuts.quickest(id) { chords in
            chords.count == 1 && chords.allSatisfy { $0.control || $0.alt } && shortcuts.leads(chords, to: action, context: context)
        }
    }

    /// Whether something stands over the chats that has the keyboard to itself.
    var isCovered: Bool { SheetStack.shared?.isUp == true || ColosseumDoor.shared?.isUp == true }

    /// Whether a menu is open in front of a control. The keys are the menu's until it closes.
    private func isBehindMenu(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard let root = gtk_widget_get_root(widget), let menu = tailscode_key_popover(ptr(UnsafeMutableRawPointer(root)))
        else { return false }
        return widget != menu && gtk_widget_is_ancestor(widget, menu) == 0
    }

    /// Whether a control belongs to a pane other than the focused one, which no key acts on.
    private func isInAnotherPane(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        let active = activePane
        return splitHost.orderedPanes.contains { $0 !== active && gtk_widget_is_ancestor(widget, $0.frame) != 0 }
    }

    /// What the button that opens a paused or a small pane is known by. Enter does it, which is no
    /// shortcut of its own.
    static let opensPane = "pane.open"

    private static let enter = KeyChord.canonical(keyval: Keymap.enter, state: 0)
    private static let space = KeyChord.canonical(keyval: 0x20, state: 0)

    /// Everything about where the keyboard is that changes what a key does.
    private func ground(in window: UnsafeMutablePointer<GtkWidget>) -> KeyLegends.Ground {
        KeyLegends.Ground(
            context: keyContext(in: window), vim: vimWithTheKeyboard?.mode, awaiting: awaitsApproval,
            claims: focused == .transcript ? activePane.claimsKind : "", keys: shortcutsRead)
    }

    var awaitsApproval: Bool { activePane.lastState?.pendingPermissions.isEmpty == false }

    private func reaches(_ chords: [KeyChord], id: String, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard let action = ShortcutRegistry.definition(id)?.action else { return false }
        if let vim = vimWithTheKeyboard { return vim.leads(chords, to: action, keys: shortcuts) }
        let context = keyContext(in: window)
        if focused == .transcript, let first = chords.first, activePane.claims(first, typing: context == .insert) { return false }
        return shortcuts.leads(
            chords, to: action, context: context, awaitingApproval: context == .normal && awaitsApproval)
    }

    /// The first nine chats wear the number that opens them.
    private func numberedChats(on native: UnsafeMutablePointer<GtkWidget>) -> [KeyTarget.Tag] {
        sidebarRows.prefix(9).enumerated().compactMap { index, row in
            row.widget.flatMap { KeyTarget.Tag(row: $0, as: "chat.open\(index + 1)", on: native) }
        }
    }

    /// The answers in sight. What can be done to one shows only while a pointer rests on it, so a
    /// hand on the keys gets the same verbs as a menu.
    private func messagesWithoutMenus(on native: UnsafeMutablePointer<GtkWidget>) -> [KeyTarget] {
        guard native == window, !isCovered, !keySheet.isUp else { return [] }
        return splitHost.orderedPanes.flatMap { $0.answersInSight(on: native) }
    }
}
