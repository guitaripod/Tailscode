import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// One card on the arena's roster: a dot in the fighter's ink, its name and move, its chat, a bar
/// of the window it has left, and while it waits on the person the whole of what it asks with the
/// answers in place, in the same card the peek holds. A running agent with no fight sits in the
/// stands on the same card, its chat and what it is doing under the word for the stands. A click
/// anywhere but an answer puts its peek in the inspector.
final class AgentsArenaCard: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private let body = Gtk.groupBox(GTK_ORIENTATION_VERTICAL, spacing: 5, spoken: "")
    var onPeek: (() -> Void)?

    static let width: Int32 = 210
    static let askWidth: Int32 = 340

    private let dot = WallLayer()
    private let bar = WallLayer()
    private let name = Gtk.label("", css: "agents-arena-name", selectable: false)
    private let move = Gtk.word("", css: "agents-arena-move")
    private let title = Gtk.label("", css: "agents-arena-title", selectable: false)
    private let left = Gtk.word("", css: "agents-arena-left")
    private let meter = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
    private let askHolder = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
    private let lead = Gtk.label("", css: "agents-lead", wrap: true, selectable: false)
    private let actions: AgentsActions
    private let select: @Sendable (String) -> Void
    private(set) var ask: AgentsAskCard?
    private var ink = PartyInk(red: 1, green: 1, blue: 1)
    private var health: Double?
    private var flash = 0.0
    private(set) var isAsking = false
    private(set) var isSeat = false

    var isSelected = false {
        didSet { if isSelected != oldValue { AgentsParts.setClass(body, "agents-selected", isSelected) } }
    }

    init(actions: AgentsActions, select: @escaping @Sendable (String) -> Void) {
        self.actions = actions
        self.select = select
        widget = adw_clamp_new()!
        adw_clamp_set_child(op(UnsafeMutableRawPointer(widget)), body)
        gtk_widget_set_valign(widget, GTK_ALIGN_START)
        Gtk.addClass(body, "agents-arena-card")
        fit(Self.width)
        gtk_widget_set_size_request(dot.widget, 8, 8)
        gtk_widget_set_valign(dot.widget, GTK_ALIGN_CENTER)
        gtk_widget_set_can_target(dot.widget, 0)
        dot.draw = { [weak self] snapshot, width, height in
            guard let self else { return }
            tailscode_snap_disc(snapshot.raw, width / 2, height / 2, 4, ink.red, ink.green, ink.blue, isSeat ? 0.45 : 1)
        }
        gtk_widget_set_size_request(bar.widget, -1, 4)
        gtk_widget_set_hexpand(bar.widget, 1)
        gtk_widget_set_valign(bar.widget, GTK_ALIGN_CENTER)
        gtk_widget_set_can_target(bar.widget, 0)
        bar.draw = { [weak self] snapshot, width, height in
            guard let self else { return }
            tailscode_snap_rounded_fill(snapshot.raw, 0, 0, width, height, 2, 1, 1, 1, 0.12)
            let share = max(0, min(1, health ?? 0))
            tailscode_snap_rounded_fill(snapshot.raw, 0, 0, width * share, height, 2, ink.red, ink.green, ink.blue, 1)
        }
        gtk_widget_set_hexpand(name, 1)
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_box_append(ptr(head), dot.widget)
        gtk_box_append(ptr(head), name)
        gtk_box_append(ptr(head), move)
        gtk_box_append(ptr(meter), bar.widget)
        gtk_box_append(ptr(meter), left)
        gtk_box_append(ptr(askHolder), lead)
        gtk_box_append(ptr(body), head)
        gtk_box_append(ptr(body), title)
        gtk_box_append(ptr(body), meter)
        gtk_box_append(ptr(body), askHolder)
        gtk_widget_set_visible(askHolder, 0)
        Gtk.onPrimaryRelease(body) { [weak self] in Gtk.onMain { [weak self] in self?.onPeek?() } }
    }

    func configure(_ card: ArenaCard, ask asked: AgentAskCard?, now: Date) {
        isSeat = false
        let changed = PartyInk(red: card.ink.red, green: card.ink.green, blue: card.ink.blue)
        let redraw = changed != ink || health != card.health || abs(flash - card.flash) > 0.05
        ink = changed
        health = card.health
        flash = card.flash
        AgentsParts.setText(name, card.name)
        AgentsParts.setText(title, card.title)
        let moveTitle = card.move.title
        setMove(moveTitle?.uppercased() ?? "", ink: changed)
        AgentsParts.setVisible(move, moveTitle != nil)
        AgentsParts.setText(left, card.health.map(Self.percent) ?? "—")
        AgentsParts.setVisible(meter, true)
        let waiting = card.needsYou && asked != nil
        isAsking = waiting
        AgentsParts.setClass(body, "agents-arena-asking", waiting)
        AgentsParts.setClass(body, "agents-arena-seat", false)
        fit(waiting ? Self.askWidth : Self.width)
        AgentsParts.setVisible(askHolder, waiting)
        if let asked, waiting { configureAsk(asked, now: now) }
        if redraw {
            dot.redraw()
            bar.redraw()
        }
        tailscode_set_accessible_label(body, spoken(card, ask: waiting ? asked?.ask : nil))
    }

    /// A running agent with no fight: its chat, what it is doing, and the stands it sits in.
    func configure(seat chip: WallChip) {
        isSeat = true
        isAsking = false
        ink = PartyInk(red: 1, green: 1, blue: 1)
        health = nil
        AgentsParts.setText(name, chip.title)
        AgentsParts.setText(title, chip.words)
        setMove(ArenaStands.label.uppercased(), ink: nil)
        AgentsParts.setVisible(move, true)
        AgentsParts.setVisible(meter, false)
        AgentsParts.setVisible(askHolder, false)
        AgentsParts.setClass(body, "agents-arena-asking", false)
        AgentsParts.setClass(body, "agents-arena-seat", true)
        fit(Self.width)
        dot.redraw()
        tailscode_set_accessible_label(body, ArenaStands.spoken(chip))
    }

    /// The answers' state moved: Approving…, Sent, or why it could not send.
    func refreshAnswers() {
        ask?.refreshButtons()
    }

    func tick(now: Date) {
        ask?.tick(now: now)
    }

    private func configureAsk(_ card: AgentAskCard, now: Date) {
        AgentsParts.setText(lead, card.ask.lead)
        let view: AgentsAskCard
        if let ask {
            view = ask
        } else {
            view = AgentsAskCard(actions: actions, select: select)
            view.showsHeader = false
            Gtk.removeClass(view.widget, "agents-card")
            Gtk.removeClass(view.widget, "agents-card-needs")
            gtk_box_append(ptr(askHolder), view.widget)
            ask = view
        }
        view.apply(card, state: actions.state(card.id), now: now)
    }

    /// Holds the card at `width` however long the words inside it: a command wraps rather than
    /// stretching the card across the roster.
    private func fit(_ width: Int32) {
        let clamp = op(UnsafeMutableRawPointer(widget))
        guard adw_clamp_get_maximum_size(clamp) != width else { return }
        adw_clamp_set_unit(clamp, ADW_LENGTH_UNIT_PX)
        adw_clamp_set_maximum_size(clamp, width)
        adw_clamp_set_tightening_threshold(clamp, width)
        gtk_widget_set_size_request(widget, width, -1)
    }

    private func setMove(_ text: String, ink: PartyInk?) {
        let escaped = BrainUI.escape(text)
        guard let ink else {
            gtk_label_set_markup(op(move), escaped)
            return
        }
        let hex = String(
            format: "#%02x%02x%02x", Int(ink.red * 255), Int(ink.green * 255), Int(ink.blue * 255))
        gtk_label_set_markup(op(move), "<span foreground=\"\(hex)\">\(escaped)</span>")
    }

    private static func percent(_ share: Double) -> String {
        max(0, min(1, share)).formatted(.percent.precision(.fractionLength(0)))
    }

    private func spoken(_ card: ArenaCard, ask: AgentAsk?) -> String {
        var parts = [card.name, card.title, card.status]
        if let health = card.health { parts.append(Localized.text("%@ of its window left", Self.percent(health))) }
        if let title = card.move.title { parts.append(title) }
        if let ask { parts.append(ask.object ?? ask.lead) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The words the card shows, for a check.
    var texts: [String] {
        [name, title, left, lead].compactMap { gtk_label_get_text(op($0)).map { String(cString: $0) } }
            + [gtk_label_get_text(op(move)).map { String(cString: $0) } ?? ""]
    }
}
