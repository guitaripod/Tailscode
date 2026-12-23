import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The keyboard outside the main window: every window and menu the app opens can be worked without
/// a pointer, and an open menu keeps the keys that are about it to itself.
extension KeyLayer {
    /// Follows a window from the moment it opens. The main one reads its own keys and asks here
    /// first; any other hands them over, because most of them know only a few.
    func watch(_ window: UnsafeMutablePointer<GtkWidget>) {
        Gtk.onPressCapture(window) { [weak self] _, _ in
            self?.handIsOnKeys = false
            self?.leave()
        }
        let hold = Gtk.WeakWidget(window)
        showFocus(in: window)
        Gtk.onNotify(UnsafeMutableRawPointer(window), property: "focus-visible") { [weak self] in
            if let window = hold.widget { self?.showFocus(in: window) }
        }
        Gtk.onNotify(UnsafeMutableRawPointer(window), property: "is-active") { [weak self] in
            self?.refresh()
            guard let window = hold.widget, gtk_window_is_active(ptr(window)) == 0 else { return }
            self?.leave()
            self?.letGo()
        }
        Gtk.onKeyRelease(window) { [weak self] keyval, _ in self?.keyReleased(keyval) }
        Gtk.onNotify(UnsafeMutableRawPointer(window), property: "focus-widget") { [weak self] in
            self?.refresh()
            guard let window = hold.widget else { return }
            tailscode_key_focus_moved(window)
            self?.showFocus(in: window)
        }
        guard window != mainWindow?.window else { return }
        Gtk.onKey(window, overMenus: true) { [weak self] keyval, state in
            guard let self, let window = hold.widget else { return false }
            return self.reads(keyval: keyval, state: state, in: window, asking: true) == true
        }
        Gtk.onLeftoverKey(window) { [weak self] keyval, state in
            guard let self, let window = hold.widget else { return false }
            return self.readsLeftover(keyval: keyval, state: state, in: window)
        }
    }

    /// Marks the thing with the keyboard for as long as the keys are what is being used. The toolkit
    /// does it for three seconds and only for the keys it reads itself, which leaves a hand that
    /// stops to think, or came here by one of the app's own keys, with nothing to go by.
    private func showFocus(in window: UnsafeMutablePointer<GtkWidget>) {
        guard handIsOnKeys, gtk_window_get_focus_visible(ptr(window)) == 0, gtk_window_is_active(ptr(window)) != 0,
            !Gtk.focusTakesText(window)
        else { return }
        gtk_window_set_focus_visible(ptr(window), 1)
    }

    /// A key before anything in the window reads it: the letters' own while they are up, the key that
    /// puts them up when `asking`, and what an open menu makes of it. True is taken, false belongs to
    /// the menu's own widgets and to nothing behind it, nil is the window's.
    func reads(keyval: UInt32, state: UInt32, in window: UnsafeMutablePointer<GtkWidget>, asking: Bool) -> Bool? {
        guard let chord = KeyChord.canonical(keyval: keyval, state: state) else { return nil }
        handIsOnKeys = true
        showFocus(in: window)
        if grips(chord) { return true }
        if isHinting { return take(chord) ? true : nil }
        guard !spared.contains(where: { $0.window.widget == window && $0.records() }) else { return nil }
        if chord == Self.escape, window != mainWindow?.window, tailscode_key_swallows_escape(window) != 0 {
            escapes(from: window)
            return true
        }
        if window != mainWindow?.window, chord == Self.aheadChord, goesAhead(in: window) { return true }
        if Self.presses.contains(chord), tailscode_key_enters_row(window) != 0 { return true }
        if chord == Self.down || chord == Self.up, window != mainWindow?.window, tailscode_key_on_row(window) != 0,
            tailscode_key_walk(window, chord == Self.down ? 1 : 0) != 0
        {
            return true
        }
        let popover = tailscode_key_popover(window)
        if popover == nil, !held.isEmpty, !Gtk.focusTakesText(window), finishes(chord, in: window) { return true }
        if asking || popover != nil, asksForHints(chord, in: .insert) { return begin(in: window) ? true : nil }
        guard let popover else { return nil }
        if tailscode_key_popover_speaks(popover) != 0 || Gtk.focusTakesText(window) { return false }
        return reads(chord, menu: popover, in: window)
    }

    /// A key that a menu with keys of its own had no use for, which means there what it means in
    /// every other menu.
    func readsLeftover(keyval: UInt32, state: UInt32, menu popover: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard !isHinting, let chord = KeyChord.canonical(keyval: keyval, state: state),
            let window = gtk_widget_get_root(popover).map({ UnsafeMutablePointer<GtkWidget>(ptr(UnsafeMutableRawPointer($0))) })
        else { return false }
        return reads(chord, menu: popover, in: window) == true
    }

    /// What a menu makes of a key. Letters that mean nothing to it stop here, so none of them ever
    /// acts on the window behind it.
    private func reads(
        _ chord: KeyChord, menu popover: UnsafeMutablePointer<GtkWidget>, in window: UnsafeMutablePointer<GtkWidget>
    ) -> Bool? {
        guard let step = MenuKey(chord) else { return chord.control || chord.alt ? nil : false }
        switch step {
        case .down: gtk_widget_child_focus(popover, GTK_DIR_DOWN)
        case .up: gtk_widget_child_focus(popover, GTK_DIR_UP)
        case .next: gtk_widget_child_focus(popover, GTK_DIR_TAB_FORWARD)
        case .previous: gtk_widget_child_focus(popover, GTK_DIR_TAB_BACKWARD)
        case .first: tailscode_key_focus_end(popover, 0)
        case .last: tailscode_key_focus_end(popover, 1)
        case .press: return tailscode_key_focus(window).map { gtk_widget_activate($0) != 0 } ?? false
        case .close: gtk_popover_popdown(ptr(popover))
        case .hints: begin(in: window)
        case .nothing: break
        case .across: return false
        }
        return true
    }

    /// The key that presses what a window is there for.
    static let ahead = "ctrl+enter"
    private static let aheadChord = SurfaceKey(ahead)?.chord
    private static let aheadName = SurfaceKey(ahead, .always)?.name

    /// Presses what this window is there for, wherever a scroll has left it. Whether there is anything
    /// that can be pressed.
    private func goesAhead(in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard tailscode_key_popover(window) == nil, let button = Self.aheadName.flatMap({ tailscode_key_named(window, $0) })
        else { return false }
        tailscode_key_press(button, TAILSCODE_KEY_PRESS, nil)
        return true
    }

    private static let escape = KeyChord.canonical(keyval: Keymap.escape, state: 0)
    private static let down = KeyChord.canonical(keyval: Keymap.down, state: 0)
    private static let up = KeyChord.canonical(keyval: Keymap.up, state: 0)
    private static let presses = [Keymap.enter, 0x20].compactMap { KeyChord.canonical(keyval: $0, state: 0) }

    /// Escape goes one step at a time. It takes the keyboard off a field with words in it, so a hand
    /// that only meant to stop typing loses nothing and the keys work the window; with nothing being
    /// typed it closes the window, and asks first where that would throw words away.
    private func escapes(from window: UnsafeMutablePointer<GtkWidget>) {
        held = []
        if tailscode_key_steps_back(window) != 0 { return }
        if let field = tailscode_key_focus(window), Gtk.focusTakesText(window), tailscode_key_has_words(field) != 0 {
            left = Gtk.WeakWidget(field)
            return tailscode_key_let_go_of_focus(window)
        }
        guard guarded.contains(where: { $0.window.widget == window && $0.hasWords() }) else {
            return gtk_window_close(ptr(window))
        }
        let hold = Gtk.WeakWidget(window)
        Dialogs.confirm(
            title: Localized.text("Discard what you wrote?"), body: Localized.text("It has not been saved."),
            confirmLabel: Localized.text("Discard"), parent: window
        ) {
            Gtk.onMain { hold.widget.map { gtk_window_close(ptr($0)) } }
        }
    }

    /// Asks before Escape closes a window that would take what was written in it along.
    func guards(_ window: UnsafeMutablePointer<GtkWidget>, while hasWords: @escaping () -> Bool) {
        guarded = guarded.filter { $0.window.widget != nil } + [(Gtk.WeakWidget(window), hasWords)]
    }

    /// What is left of a key once the widget with the keyboard and everything around it had no use
    /// for it: Escape steps out, the keys that move through a conversation move through it, and the
    /// app's own keys for showing keys work in all of them. What a page leaves over is still the page's.
    private func readsLeftover(keyval: UInt32, state: UInt32, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard let chord = KeyChord.canonical(keyval: keyval, state: state), tailscode_key_popover(window) == nil
        else { return false }
        if chord == Self.escape {
            escapes(from: window)
            return true
        }
        if tailscode_key_focus(window).map({ tailscode_is_page($0) != 0 }) == true { return false }
        if isSearched(by: chord, in: window) { return false }
        let resolution = shortcuts.resolve(chord, context: .normal, pending: held, awaitingApproval: false)
        held = []
        switch resolution {
        case .run(let action) where Self.showKeys.contains(action): return shows(action, in: window)
        case .pending(let chords):
            held = chords
            return true
        case .run(.insert):
            let field = left?.widget.flatMap { gtk_widget_is_ancestor($0, window) != 0 ? $0 : nil }
            guard let field = field ?? tailscode_key_page(window) else { return false }
            tailscode_key_back_to(field)
            return true
        case .run(let action): return moves(action, in: window)
        case .unbound: return false
        }
    }

    private static let showKeys: [KeyAction] = [.showHints, .toggleKeyCaps]

    private func shows(_ action: KeyAction, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        if action == .showHints { return begin(in: window) }
        showCaps(!showsCaps)
        return true
    }

    /// The keys that show keys, over something that leaves the window's other keys unread: whether
    /// this was one of them, or the start of one.
    func showsKeys(_ chord: KeyChord, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        let resolution = shortcuts.resolve(chord, context: .normal, pending: held, awaitingApproval: false)
        held = []
        switch resolution {
        case .run(let action) where Self.showKeys.contains(action): return shows(action, in: window)
        case .pending(let chords) where Self.showKeys.contains(where: { shortcuts.leads(chords, to: $0, context: .normal) }):
            held = chords
            return true
        default: return false
        }
    }

    /// The end of a sequence that shows keys, before a window that has a use of its own for the last
    /// of them reads it.
    private func finishes(_ chord: KeyChord, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard case .run(let action) = shortcuts.resolve(chord, context: .normal, pending: held, awaitingApproval: false),
            Self.showKeys.contains(action)
        else { return false }
        held = []
        return shows(action, in: window)
    }

    /// Moves through a window that has no keys of its own for it. In a list the line keys go row by
    /// row, as the arrows do, and a page in the window is what there is to move.
    private func moves(_ action: KeyAction, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        if action == .scrollDown || action == .scrollUp, tailscode_key_walk(window, action == .scrollDown ? 1 : 0) != 0 {
            return true
        }
        if let move = PageMove(action), let page = tailscode_key_page(window) {
            tailscode_page_run(page, move.script)
            return true
        }
        switch action {
        case .scrollDown: return scroll(window) { at, _ in at + 60 }
        case .scrollUp: return scroll(window) { at, _ in at - 60 }
        case .halfPageDown: return scroll(window) { at, page in at + page / 2 }
        case .halfPageUp: return scroll(window) { at, page in at - page / 2 }
        case .scrollTop: return scroll(window) { _, _ in 0 }
        case .scrollBottom: return scroll(window) { _, _ in .greatestFiniteMagnitude }
        default: return false
        }
    }

    private func scroll(
        _ window: UnsafeMutablePointer<GtkWidget>, to place: (_ at: Double, _ page: Double) -> Double
    ) -> Bool {
        guard let scroller = tailscode_key_scroller(window),
            let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))
        else { return false }
        let page = gtk_adjustment_get_page_size(adjustment)
        let asked = place(gtk_adjustment_get_value(adjustment), page)
        gtk_adjustment_set_value(
            adjustment, min(max(gtk_adjustment_get_lower(adjustment), asked), gtk_adjustment_get_upper(adjustment) - page))
        return true
    }

    /// Says that typing anywhere in a window starts a search. Letters keep doing that for everyone
    /// but a person who writes with vim, who expects them to be commands wherever nothing is being
    /// written.
    func letsLettersSearch(_ window: UnsafeMutablePointer<GtkWidget>) {
        searched = searched.filter { $0.widget != nil } + [Gtk.WeakWidget(window)]
    }

    private func isSearched(by chord: KeyChord, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        !Preferences.vimComposer && !chord.control && !chord.alt && chord.keyval < 0xFF00
            && searched.contains { $0.widget == window }
    }

    /// Leaves every key to a window for as long as it is recording them.
    func spare(_ window: UnsafeMutablePointer<GtkWidget>, while records: @escaping () -> Bool) {
        spared = spared.filter { $0.window.widget != nil } + [(Gtk.WeakWidget(window), records)]
    }

    private func asksForHints(_ chord: KeyChord, in context: KeyContext) -> Bool {
        shortcuts.resolve(chord, context: context, pending: [], awaitingApproval: false) == .run(.showHints)
    }
}
