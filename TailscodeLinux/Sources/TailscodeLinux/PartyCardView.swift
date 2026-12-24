import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What a card does when it is pressed, dragged or asked. Every closure runs on the main loop.
final class PartyActions: @unchecked Sendable {
    var activate: (Int) -> Void = { _ in }
    /// Opens the card's own panel: its name, its level, where it runs and where it sits.
    var menu: (Int, Bool) -> Void = { _, _ in }
    var stepLevel: (Int) -> Void = { _ in }
    var release: (Int) -> Void = { _ in }
    var rename: (Int, String?) -> Void = { _, _ in }
    var swap: (Int, Int) -> Void = { _, _ in }
    var replace: (Int) -> Void = { _ in }
}

/// One of the six places in the grid, which stays where it is while what it holds changes: the
/// cell is built once, the card inside it is built again only when it changes shape (filled or
/// hollow), and every other change is said to the widgets already there.
///
/// A card says three things and never one of them twice: what (the name), where (the server and
/// the door, on one line that wraps between its parts) and how hard (the meter and its word).
/// Everything a person can change about it is one right-click away, on the card itself.
final class PartyCardView: @unchecked Sendable {
    static let cardWidth: Int32 = 220
    static let cardHeight: Int32 = 102
    static let gutter: Int32 = 8

    let slot: Int
    let cell: UnsafeMutablePointer<GtkWidget>
    private let actions: PartyActions
    private let more: UnsafeMutablePointer<GtkWidget>
    private(set) var card: PartyCard
    /// What the widgets say now, so a card told the same again touches none of them.
    private struct Worn: Equatable {
        let card: PartyCard
        let asking: Bool
        let hue: String
    }

    private var worn: Worn?
    private var shape = ""
    private var body: UnsafeMutablePointer<GtkWidget>?
    private var figure: PartyFigure?
    private var bars: PartyBars?
    private var key: UnsafeMutablePointer<GtkWidget>?
    private var title: UnsafeMutablePointer<GtkWidget>?
    private var place: UnsafeMutablePointer<GtkWidget>?
    private var level: UnsafeMutablePointer<GtkWidget>?
    private var note: UnsafeMutablePointer<GtkWidget>?
    private var hollowWord: UnsafeMutablePointer<GtkWidget>?

    init(slot: Int, actions: PartyActions) {
        self.slot = slot
        self.actions = actions
        card = .hollow(slot)
        cell = gtk_overlay_new()!
        Gtk.addClass(cell, "party-cell")
        more = gtk_button_new()!
        Gtk.addClass(more, "party-more")
        gtk_button_set_child(ptr(more), Gtk.word("⋯", css: "party-more-glyph"))
        gtk_widget_set_halign(more, GTK_ALIGN_END)
        gtk_widget_set_valign(more, GTK_ALIGN_START)
        Gtk.margins(more, top: Self.gutter + 6, trailing: 6)
        gtk_widget_set_visible(more, 0)
        gtk_widget_set_focusable(more, 0)
        let words = Localized.text("Level, server, name and place")
        Tip.set(more, words)
        tailscode_set_accessible_label(more, words)
        gtk_overlay_add_overlay(op(cell), more)
        Gtk.connect(UnsafeMutableRawPointer(more), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.actions.menu(self.slot, false)
            }
        }
        Gtk.onRightClick(cell) { [weak self] _, _ in
            Gtk.onMain { [weak self] in
                guard let self, !self.card.isHollow else { return }
                self.actions.menu(self.slot, false)
            }
        }
        installDrops()
    }

    var hasFocus: Bool {
        guard let focused = tailscode_focused_widget(cell) else { return false }
        return gtk_widget_is_ancestor(focused, cell) != 0
    }

    /// The card says what it is now. A change of shape builds the card again; anything else is
    /// said to the widgets that are already there. `asking` marks the six as answers to a
    /// question, where a press replaces the card rather than takes it.
    func apply(_ card: PartyCard, asking: Bool = false) {
        let wanted = card.isHollow ? "hollow" : "filled"
        let wears = Worn(card: card, asking: asking, hue: hex(for: card.chip))
        guard wears != worn else { return }
        worn = wears
        self.card = card
        if wanted != shape {
            shape = wanted
            build()
        }
        fill(asking: asking)
    }

    private func build() {
        gtk_overlay_set_child(op(cell), nil)
        figure = nil
        bars = nil
        key = nil
        title = nil
        place = nil
        level = nil
        note = nil
        hollowWord = nil
        let made = card.isHollow ? buildHollow() : buildFilled()
        gtk_widget_set_size_request(made, Self.cardWidth, Self.cardHeight)
        Gtk.margins(made, top: Self.gutter, leading: Self.gutter)
        gtk_overlay_set_child(op(cell), made)
        body = made
        gtk_widget_set_visible(more, card.isHollow ? 0 : 1)
    }

    private func pressable() -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "party-card")
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.actions.activate(self.slot)
            }
        }
        return button
    }

    private func buildHollow() -> UnsafeMutablePointer<GtkWidget> {
        let button = pressable()
        Gtk.addClass(button, "party-card-hollow")
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        gtk_widget_set_halign(line, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(line, GTK_ALIGN_CENTER)
        let plus = Gtk.word("+", css: "party-plus")
        gtk_label_set_xalign(op(plus), 0.5)
        gtk_box_append(ptr(line), plus)
        let word = Gtk.label("", css: "party-hollow-word", wrap: true, selectable: false)
        gtk_widget_set_valign(word, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(line), word)
        hollowWord = word
        gtk_button_set_child(ptr(button), line)
        return button
    }

    /// The anatomy: the creature of the model's maker, the name and the slot's key on one line, the place under them across
    /// the whole card so a server, an agent and a door fit without a third line, and the level
    /// along the foot with whatever would stop a take said opposite it.
    private func buildFilled() -> UnsafeMutablePointer<GtkWidget> {
        let button = pressable()
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        let top = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 9)
        let figure = PartyFigure(size: 30)
        self.figure = figure
        gtk_box_append(ptr(top), figure.widget)
        let title = Gtk.label("", css: "party-title", wrap: true, selectable: false)
        gtk_label_set_max_width_chars(op(title), 15)
        gtk_label_set_wrap_mode(op(title), PANGO_WRAP_WORD_CHAR)
        gtk_label_set_xalign(op(title), 0)
        gtk_label_set_lines(op(title), 2)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_hexpand(title, 1)
        gtk_widget_set_valign(title, GTK_ALIGN_CENTER)
        self.title = title
        gtk_box_append(ptr(top), title)
        let key = Gtk.word("", css: "party-key")
        gtk_widget_set_valign(key, GTK_ALIGN_START)
        self.key = key
        gtk_box_append(ptr(top), key)
        gtk_box_append(ptr(column), top)
        let place = Gtk.label("", css: "party-place", wrap: true, selectable: false)
        gtk_label_set_max_width_chars(op(place), 30)
        gtk_label_set_wrap_mode(op(place), PANGO_WRAP_WORD)
        gtk_label_set_xalign(op(place), 0)
        gtk_label_set_yalign(op(place), 0)
        gtk_widget_set_vexpand(place, 1)
        gtk_widget_set_valign(place, GTK_ALIGN_START)
        Gtk.margins(place, top: 5)
        self.place = place
        gtk_box_append(ptr(column), place)

        let foot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.margins(foot, top: 6)
        let bars = PartyBars()
        gtk_widget_set_halign(bars.widget, GTK_ALIGN_START)
        gtk_widget_set_valign(bars.widget, GTK_ALIGN_CENTER)
        self.bars = bars
        gtk_box_append(ptr(foot), bars.widget)
        let level = Gtk.word("", css: "party-level")
        gtk_widget_set_valign(level, GTK_ALIGN_CENTER)
        self.level = level
        gtk_box_append(ptr(foot), level)
        let spacer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spacer, 1)
        gtk_box_append(ptr(foot), spacer)
        let note = Gtk.word("", css: "party-note-word")
        gtk_widget_set_valign(note, GTK_ALIGN_CENTER)
        self.note = note
        gtk_box_append(ptr(foot), note)
        gtk_box_append(ptr(column), foot)
        gtk_button_set_child(ptr(button), column)
        Gtk.makePartyDragSource(button, payload: String(slot)) { [weak self] lifted in
            Gtk.onMain { [weak self] in
                guard let self, let body = self.body else { return }
                if lifted {
                    gtk_widget_add_css_class(body, "party-card-lifted")
                } else {
                    gtk_widget_remove_css_class(body, "party-card-lifted")
                }
            }
        }
        return button
    }

    private func hex(for chip: ModelChip?) -> String {
        guard let chip else { return MatrixTheme.palette.textDim }
        return ModelTint.identityHex(
            family: chip.family, name: chip.name, in: MatrixTheme.palette)
    }

    /// Says the card's words and marks to the widgets that hold them.
    private func fill(asking: Bool) {
        guard let body else { return }
        tailscode_set_accessible_label(body, card.spoken)
        for name in ["party-card-use", "party-card-away", "party-card-there", "party-card-asking"] {
            gtk_widget_remove_css_class(body, name)
        }
        if asking { gtk_widget_add_css_class(body, "party-card-asking") }
        if card.isHollow {
            if let hollowWord {
                gtk_label_set_text(op(hollowWord), Localized.text("Add to slot %d", slot + 1))
            }
            return
        }
        let tint = card.chip.map { ModelTint.identityClass(family: $0.family, name: $0.name) }
        Gtk.setTone(body, tint, from: DialPill.modelTintClasses)
        if card.isInUse { gtk_widget_add_css_class(body, "party-card-use") }
        if card.isAway { gtk_widget_add_css_class(body, "party-card-away") }
        if card.machine != nil { gtk_widget_add_css_class(body, "party-card-there") }
        let hue = hex(for: card.chip)
        figure?.show(card.mark, inUse: card.isInUse)
        bars?.show(lit: card.bars, hex: hue)
        if let bars { gtk_widget_set_visible(bars.widget, card.takesLevels ? 1 : 0) }
        if let key {
            gtk_label_set_text(op(key), "\(card.chord)")
            Tip.set(key, Localized.text("Ctrl+Alt+%d takes this slot", card.chord))
        }
        if let title { gtk_label_set_text(op(title), card.title) }
        if let place { gtk_label_set_text(op(place), card.place) }
        if let level {
            gtk_label_set_text(op(level), card.level ?? "")
            gtk_widget_set_visible(level, card.level == nil ? 0 : 1)
        }
        if let note {
            let words = noteWords
            gtk_label_set_text(op(note), words ?? "")
            gtk_widget_set_visible(note, words == nil ? 0 : 1)
            Gtk.setTone(note, card.note == nil ? tint : nil, from: DialPill.modelTintClasses)
            if card.note == nil {
                gtk_widget_remove_css_class(note, "party-note-warn")
            } else {
                gtk_widget_add_css_class(note, "party-note-warn")
            }
        }
    }

    /// What stands at the foot of the card opposite its level: the thing that would stop a take,
    /// or that this is what the chat runs now.
    var noteWords: String? {
        card.note ?? (card.isInUse ? Localized.text("in use") : nil)
    }

    /// The control a press on this card lands on first, for a harness and for the keys that act
    /// on "the focused card".
    var anchor: UnsafeMutablePointer<GtkWidget>? { body }

    private func installDrops() {
        Gtk.acceptPartyDrops(
            on: cell,
            motion: { [weak self] payload, _, _ in
                Gtk.onMain { [weak self] in
                    guard let self, let body = self.body else { return }
                    guard let payload, Int(payload) != self.slot else { return }
                    gtk_widget_add_css_class(body, "party-card-drop")
                }
            },
            leave: { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let body = self?.body else { return }
                    gtk_widget_remove_css_class(body, "party-card-drop")
                }
            },
            drop: { [weak self] payload, _, _ in
                guard let self, let from = Int(payload), from != self.slot else { return false }
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    if let body = self.body { gtk_widget_remove_css_class(body, "party-card-drop") }
                    self.actions.swap(from, self.slot)
                }
                return true
            })
    }
}
