import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The pane beside the full list: the model under the cursor, read out.
///
/// A row has room for a name and a line; it cannot say that the same model runs on three servers
/// and which of them this person actually uses, nor let them choose the level before they take
/// it. This says both, for whichever row the arrows or the pointer rest on, so walking the list
/// is reading the catalog and nothing has to be picked to be understood. Its level ladder and its
/// list of servers are controls: a press on a rung sets the level a pick will run at, and a press
/// on a server moves the list to that server's row.
final class ModelInspectorPane: @unchecked Sendable {
    struct Asks: Sendable {
        var level: @Sendable (String?) -> Void = { _ in }
        var route: @Sendable (ModelRoute) -> Void = { _ in }
        var take: @Sendable () -> Void = {}
        var party: (@Sendable () -> Void)?
        /// Opens the week's board from the press that asked; nil when the week is not known.
        var week: (@Sendable (Gtk.WeakWidget) -> Void)?
    }

    /// What the two presses at the foot of the pane say, which is the caller's to decide: a
    /// chooser filling a slot takes a model differently from one switching a chat.
    struct Verbs: Equatable {
        var take: String
        var canTake: Bool
        var party: String?
    }

    static let width: Int32 = 324
    private static let lineChars: Int32 = 36

    let root: UnsafeMutablePointer<GtkWidget>
    private let column: UnsafeMutablePointer<GtkWidget>
    private let foot: UnsafeMutablePointer<GtkWidget>
    private var shown: ModelInspector?
    private var shownVerbs: Verbs?
    private var shownEmpty: String?
    private var isFilled = false
    var asks = Asks()

    init() {
        root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(root, "model-inspector")
        gtk_widget_set_size_request(root, Self.width, -1)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(scroller, 1)
        column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.margins(column, top: 16, bottom: 10, leading: 16, trailing: 16)
        gtk_scrolled_window_set_child(op(scroller), column)
        gtk_box_append(ptr(root), scroller)
        foot = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.margins(foot, top: 8, bottom: 14, leading: 16, trailing: 16)
        gtk_box_append(ptr(root), foot)
    }

    /// Forgets what is drawn, so the next reading redraws even when it says the same: the asks changed.
    func invalidate() { isFilled = false }

    /// Draws a model, or `empty` where the row in focus has no catalog entry to read. A reading
    /// that says what the pane already shows redraws nothing, so a cursor that moves over the
    /// same model, or a list that rebuilt around it, does not flicker the pane.
    func show(_ inspector: ModelInspector?, verbs: Verbs, empty: String) {
        guard !isFilled || inspector != shown || verbs != shownVerbs || empty != shownEmpty else {
            return
        }
        isFilled = true
        shown = inspector
        shownVerbs = verbs
        shownEmpty = empty
        Gtk.removeChildren(of: column)
        Gtk.removeChildren(of: foot)
        guard let inspector else {
            let note = Gtk.label(empty, css: "inspector-empty", wrap: true, selectable: false)
            gtk_label_set_max_width_chars(op(note), 30)
            gtk_label_set_justify(op(note), GTK_JUSTIFY_CENTER)
            gtk_widget_set_vexpand(note, 1)
            gtk_widget_set_valign(note, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(column), note)
            gtk_widget_set_visible(foot, 0)
            return
        }
        gtk_widget_set_visible(foot, 1)
        gtk_box_append(ptr(column), head(inspector))
        if !inspector.tags.isEmpty { gtk_box_append(ptr(column), tags(inspector.tags)) }
        if !inspector.facts.isEmpty { gtk_box_append(ptr(column), facts(inspector.facts)) }
        if let card = inspector.intel {
            gtk_box_append(ptr(column), ModelIntelCardView.make(card, onWeek: asks.week))
        }
        if inspector.takesLevels { levels(inspector) }
        routes(inspector)
        fillFoot(inspector, verbs: verbs)
    }

    /// The words the pane is showing, for a check that reads it as a person would.
    var spoken: [String] {
        guard let shown else { return shownEmpty.map { [$0] } ?? [] }
        return [shown.title, shown.id] + shown.routes.map(\.place) + [shown.consequence]
            + (shown.intel.map { [$0.spoken] } ?? [])
    }

    var shownInspector: ModelInspector? { shown }

    private func head(_ inspector: ModelInspector) -> UnsafeMutablePointer<GtkWidget> {
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        let ball = PartyBall(size: 38)
        let hue =
            inspector.chip.map {
                ModelTint.identityHex(family: $0.family, name: $0.name, in: MatrixTheme.palette)
            } ?? MatrixTheme.palette.textDim
        ball.show(hex: hue, inUse: inspector.isRunning)
        gtk_box_append(ptr(head), ball.widget)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_hexpand(words, 1)
        let title = Gtk.label(inspector.title, css: "inspector-title", wrap: true, selectable: false)
        gtk_label_set_xalign(op(title), 0)
        gtk_label_set_max_width_chars(op(title), 22)
        gtk_box_append(ptr(words), title)
        gtk_box_append(ptr(words), idButton(inspector.id))
        gtk_box_append(ptr(head), words)
        return head
    }

    /// The id a request carries, as a press that copies it: a person who wants it wants it in a
    /// config file, and a label to drag across is a slower way to the same clipboard.
    private func idButton(_ id: String) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "inspector-id-button")
        gtk_widget_set_halign(button, GTK_ALIGN_START)
        let label = Gtk.label(id, css: "inspector-id", wrap: true, selectable: false)
        gtk_label_set_xalign(op(label), 0)
        gtk_label_set_max_width_chars(op(label), 28)
        gtk_button_set_child(ptr(button), label)
        Tip.set(button, Localized.text("Copy the model's id"))
        tailscode_set_accessible_label(button, Localized.text("Copy %@", id))
        let hold = Gtk.WeakWidget(label)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") {
            Gtk.onMain {
                Gtk.copyToClipboard(id)
                guard let label = hold.widget else { return }
                gtk_label_set_text(op(label), Localized.text("Copied"))
                Gtk.after(1100) {
                    Gtk.onMain {
                        if let label = hold.widget { gtk_label_set_text(op(label), id) }
                    }
                }
            }
        }
        return button
    }

    /// What kind of door it goes through and what it can read, on one line that wraps between
    /// the facts.
    private func tags(_ words: [String]) -> UnsafeMutablePointer<GtkWidget> {
        note(words.joined(separator: " · "), css: "inspector-note", top: 9)
    }

    /// The numbers, each over the word that says what it counts, in columns of one width.
    private func facts(_ facts: [ModelInspector.Fact]) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.addClass(row, "inspector-facts")
        gtk_box_set_homogeneous(ptr(row), 1)
        Gtk.margins(row, top: 12)
        for fact in facts {
            let cell = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
            let value = Gtk.word(fact.value, css: "inspector-fact-value")
            gtk_label_set_xalign(op(value), 0.5)
            gtk_box_append(ptr(cell), value)
            let label = Gtk.label(fact.label, css: "inspector-fact-label", wrap: true, selectable: false)
            gtk_label_set_justify(op(label), GTK_JUSTIFY_CENTER)
            gtk_label_set_xalign(op(label), 0.5)
            gtk_label_set_max_width_chars(op(label), 9)
            gtk_box_append(ptr(cell), label)
            tailscode_set_accessible_label(cell, fact.value + " " + fact.label)
            gtk_box_append(ptr(row), cell)
        }
        return row
    }

    private func levels(_ inspector: ModelInspector) {
        gtk_box_append(ptr(column), PartyCardMenu.heading(Localized.text("Level")))
        let asks = self.asks
        gtk_box_append(
            ptr(column),
            PartyLadder.make(inspector.rungs, on: inspector.rung, wraps: true) { asks.level($0) })
        guard let held = inspector.rungs.first(where: { $0.id == inspector.rung }) else { return }
        let words = held.isServer ? held.title + ": " + held.caption : held.caption
        guard !words.isEmpty else { return }
        gtk_box_append(ptr(column), note(words, css: "inspector-note", top: 5))
    }

    /// Every server that runs the model, the row's own lit. A press goes to that server's row.
    private func routes(_ inspector: ModelInspector) {
        guard !inspector.routes.isEmpty else { return }
        gtk_box_append(ptr(column), PartyCardMenu.heading(Localized.text("Runs on")))
        let asks = self.asks
        for route in inspector.routes {
            let button = PartyCardMenu.choice(
                route.server, detail: route.detail, on: route.id == inspector.route,
                mark: route.isCurrent ? Localized.text("this chat") : nil
            ) { asks.route(route) }
            if route.answers == false { Gtk.addClass(button, "party-menu-choice-away") }
            gtk_box_append(ptr(column), button)
        }
    }

    private func fillFoot(_ inspector: ModelInspector, verbs: Verbs) {
        gtk_box_append(ptr(foot), note(inspector.consequence, css: "inspector-consequence", top: 0))
        if let wall = inspector.wall {
            gtk_box_append(ptr(foot), note(wall, css: "inspector-warn", top: 0))
        }
        if let cost = inspector.switchCost {
            gtk_box_append(ptr(foot), note(cost, css: "inspector-note", top: 0))
        }
        let asks = self.asks
        let take = PartyCardMenu.verb(verbs.take, primary: true, enabled: verbs.canTake) {
            asks.take()
        }
        gtk_box_append(ptr(foot), take)
        if let slot = inspector.slot {
            gtk_box_append(
                ptr(foot),
                note(
                    Localized.text("In your party, slot %d", slot + 1), css: "inspector-note",
                    top: 0, centered: true))
        } else if let words = verbs.party, let party = asks.party {
            gtk_box_append(ptr(foot), PartyCardMenu.verb(words, primary: false, enabled: true) { party() })
        }
    }

    private func note(
        _ words: String, css: String, top: Int32, centered: Bool = false
    ) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(words, css: css, wrap: true, selectable: false)
        gtk_label_set_xalign(op(label), centered ? 0.5 : 0)
        if centered { gtk_label_set_justify(op(label), GTK_JUSTIFY_CENTER) }
        gtk_label_set_max_width_chars(op(label), Self.lineChars)
        if top > 0 { Gtk.margins(label, top: top) }
        return label
    }
}
