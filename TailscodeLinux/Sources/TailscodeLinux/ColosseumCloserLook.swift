import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A closer look at one agent, on a panel that floats beside it: what the tower knows of it when it
/// is watched, what the listing says when it is not. The world goes on behind it, and has the room
/// back once nobody has touched the panel for a while.
final class ColosseumCloserLook: @unchecked Sendable {
    static let width: Int32 = 400
    /// How long it stays with nobody touching it.
    static let lasts: TimeInterval = 20
    private static let margin: Int32 = 16
    /// What it leaves at the top for the headline and the corner's buttons.
    private static let head: Int32 = 64
    private static let fade: guint = 160
    /// A conversation that streams changes what is known of it far faster than anybody reads.
    private static let flushEvery: UInt32 = 250

    let widget: UnsafeMutablePointer<GtkWidget> = gtk_revealer_new()!
    let peek: AgentPeekView
    /// Told whom it looked at when it goes away, by itself or by its own button.
    var onClose: (String) -> Void = { _ in }
    private(set) var key: String?
    private let source: any AgentsSource
    private var board = AgentBoard.empty
    private var facts: AgentFacts?
    private var heard: AgentFacts??
    private var isFlushing = false
    private var listening: Task<Void, Never>?
    private var touchedAt = Date()

    init(actions: AgentsActions, source: any AgentsSource) {
        self.source = source
        peek = AgentPeekView(actions: actions)
        let panel = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(panel, "colosseum-look")
        gtk_widget_set_overflow(panel, GTK_OVERFLOW_HIDDEN)
        gtk_widget_set_vexpand(peek.widget, 0)
        gtk_scrolled_window_set_propagate_natural_height(op(peek.widget), 1)
        gtk_box_append(ptr(panel), peek.widget)
        gtk_revealer_set_child(op(widget), panel)
        gtk_revealer_set_transition_type(op(widget), GTK_REVEALER_TRANSITION_TYPE_CROSSFADE)
        gtk_revealer_set_transition_duration(op(widget), Self.fade)
        gtk_widget_set_valign(widget, GTK_ALIGN_START)
        gtk_widget_set_visible(widget, 0)
        Gtk.onNotify(UnsafeMutableRawPointer(widget), property: "child-revealed") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.key == nil else { return }
                gtk_widget_set_visible(self.widget, 0)
            }
        }
        Hands.lay(on: panel, Hands(moved: { [weak self] _, _ in self?.touch() }, pressed: { [weak self] _, _, _ in self?.touch() }))
        peek.onClose = { [weak self] in Gtk.onMain { [weak self] in self?.close() } }
    }

    var isUp: Bool { key != nil }

    /// Whether the keyboard is in it.
    var hasFocus: Bool {
        guard let root = gtk_widget_get_root(widget), let focused = gtk_root_get_focus(root) else { return false }
        return gtk_widget_is_ancestor(focused, widget) != 0
    }

    /// Looks closer at one of the board's, from the side of the world it does not stand on. Asked for
    /// one nobody knows of, it stays away.
    func show(_ key: String, on board: AgentBoard, atLeft: Bool, in size: (width: Int32, height: Int32)) {
        guard AgentPeekSubject.find(key, in: board) != nil else { return }
        self.board = board
        let isNew = key != self.key
        self.key = key
        touch()
        fit(size)
        if isNew {
            facts = nil
            heard = nil
            gtk_widget_set_halign(widget, atLeft ? GTK_ALIGN_START : GTK_ALIGN_END)
            listen()
        }
        say(now: Date())
        gtk_widget_set_visible(widget, 1)
        gtk_revealer_set_reveal_child(op(widget), 1)
    }

    func close() {
        guard let key else { return }
        self.key = nil
        listening?.cancel()
        listening = nil
        gtk_revealer_set_reveal_child(op(widget), 0)
        onClose(key)
    }

    /// Takes the keyboard into it.
    func takeFocus() { _ = gtk_widget_child_focus(widget, GTK_DIR_TAB_FORWARD) }

    /// Keeps it inside a window that changed its size.
    func fit(_ size: (width: Int32, height: Int32)) {
        gtk_widget_set_size_request(peek.widget, max(240, min(Self.width, size.width - 2 * Self.margin)), -1)
        Gtk.margins(widget, top: Self.head, bottom: Self.margin, leading: Self.margin, trailing: Self.margin)
        gtk_scrolled_window_set_max_content_height(op(peek.widget), max(160, size.height - Self.head - Self.margin - 2))
    }

    /// Somebody is there.
    func touch() { touchedAt = Date() }

    /// Says what the board says now of the one it shows. One that has gone from it is let go of, and so
    /// is a panel nobody has touched for a while with nothing typed into it.
    func update(_ board: AgentBoard, now: Date) {
        guard let key else { return }
        self.board = board
        if !peek.nudgeText.isEmpty { touch() }
        guard AgentPeekSubject.find(key, in: board) != nil, now.timeIntervalSince(touchedAt) < Self.lasts else { return close() }
        say(now: now)
    }

    /// What was asked of an agent has got somewhere.
    func answered(_ key: String) {
        guard key == self.key else { return }
        touch()
        peek.refreshControls()
    }

    private func say(now: Date) {
        guard let key, let subject = AgentPeekSubject.find(key, in: board) else { return }
        peek.show(subject, facts: facts, now: now)
    }

    /// Hears what the tower knows of it for as long as it is shown and somebody can see it.
    func listen() {
        listening?.cancel()
        guard let key else { return }
        let source = source
        listening = Task { [weak self] in
            for await facts in await source.facts(for: key) {
                guard !Task.isCancelled else { return }
                Gtk.onMain { [weak self] in self?.hear(facts, of: key) }
            }
        }
    }

    func rest() {
        listening?.cancel()
        listening = nil
    }

    private func hear(_ facts: AgentFacts?, of key: String) {
        guard key == self.key else { return }
        heard = .some(facts)
        guard !isFlushing else { return }
        isFlushing = true
        flush()
        Gtk.after(Self.flushEvery) { [weak self] in
            self?.isFlushing = false
            self?.flush()
        }
    }

    private func flush() {
        guard let heard else { return }
        self.heard = nil
        facts = heard
        say(now: Date())
    }
}
