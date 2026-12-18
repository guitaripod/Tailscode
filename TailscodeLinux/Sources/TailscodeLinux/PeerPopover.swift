import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The list an `@` opens over the prompt box (docs/model-swarm.md §3.1): `@` alone is the party as
/// one row of balls, letters are at most four model rows, each the house ball, the title and a
/// second line of model, door and machine, with `slot n` at the trailing edge. It paints and it
/// walks; what it shows is `PeerMention`'s, and a pick is handed back.
final class PeerPopover: @unchecked Sendable {
    private let anchor: UnsafeMutablePointer<GtkWidget>
    private var popover: UnsafeMutablePointer<GtkWidget>?
    private var answer = PeerMentionAnswer.empty
    private var choices: [PeerMentionRow] = []
    private var rows: [UnsafeMutablePointer<GtkWidget>] = []
    private(set) var cursor = 0
    var onPick: ((PeerMentionRow) -> Void)?

    init(anchor: UnsafeMutablePointer<GtkWidget>) {
        self.anchor = anchor
    }

    var isShown: Bool { popover.map { gtk_widget_get_visible($0) != 0 } ?? false }

    var selected: PeerMentionRow? { choices.indices.contains(cursor) ? choices[cursor] : nil }

    /// What the list says right now, for the harness: the rows, the dimmed ones marked.
    var reading: String {
        guard isShown else { return "hidden" }
        if answer.leadCannotLead { return "cannot-lead" }
        return choices.enumerated().map { index, row in
            (index == cursor ? ">" : "") + row.candidate.title + (row.candidate.takesCalls ? "" : "(dim)")
        }.joined(separator: ",")
    }

    func show(_ answer: PeerMentionAnswer) {
        let keep = selected
        self.answer = answer
        choices = answer.party + answer.models
        cursor = keep.flatMap { kept in choices.firstIndex { $0.candidate == kept.candidate } } ?? 0
        guard !choices.isEmpty || answer.leadCannotLead else {
            dismiss()
            return
        }
        paint()
    }

    func move(by delta: Int) {
        let count = choices.count
        guard count > 0 else { return }
        cursor = ((cursor + delta) % count + count) % count
        paint()
    }

    func dismiss() {
        guard let popover, gtk_widget_get_visible(popover) != 0 else { return }
        gtk_popover_popdown(ptr(popover))
    }

    /// A row that cannot be chosen shakes and stays.
    func shake() {
        guard rows.indices.contains(cursor) else { return }
        let row = rows[cursor]
        Gtk.addClass(row, "peer-shake")
        let bits = UInt(bitPattern: row)
        Gtk.after(420) { [weak self] in
            guard let self, let shaken = self.rows.first(where: { UInt(bitPattern: $0) == bits }) else { return }
            Gtk.removeClass(shaken, "peer-shake")
        }
    }

    private func paint() {
        let popover = self.popover ?? make()
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        Gtk.addClass(column, "peer-list")
        rows = []
        if answer.leadCannotLead {
            gtk_box_append(ptr(column), Gtk.label(Localized.text("Models"), css: "peer-section", selectable: false))
            let line = Gtk.label(PeerReading.cannotLead, css: "row-detail", selectable: false)
            Gtk.addClass(line, "peer-row-dim")
            gtk_box_append(ptr(column), line)
        }
        if !answer.party.isEmpty {
            gtk_box_append(ptr(column), Gtk.label(Localized.text("Party"), css: "peer-section", selectable: false))
            let strip = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
            for (index, row) in answer.party.enumerated() {
                let tile = partyTile(row, index: index)
                rows.append(tile)
                gtk_box_append(ptr(strip), tile)
            }
            gtk_box_append(ptr(column), strip)
        }
        if !answer.models.isEmpty {
            gtk_box_append(ptr(column), Gtk.label(Localized.text("Models"), css: "peer-section", selectable: false))
            for (offset, row) in answer.models.enumerated() {
                let item = modelRow(row, index: answer.party.count + offset)
                rows.append(item)
                gtk_box_append(ptr(column), item)
            }
        }
        gtk_popover_set_child(ptr(popover), column)
        gtk_popover_popup(ptr(popover))
    }

    private func make() -> UnsafeMutablePointer<GtkWidget> {
        let popover = gtk_popover_new()!
        gtk_widget_set_parent(popover, anchor)
        gtk_popover_set_autohide(ptr(popover), 0)
        gtk_popover_set_has_arrow(ptr(popover), 0)
        gtk_popover_set_position(ptr(popover), GTK_POS_TOP)
        Gtk.addClass(popover, "peer-popover")
        self.popover = popover
        return popover
    }

    private func partyTile(_ row: PeerMentionRow, index: Int) -> UnsafeMutablePointer<GtkWidget> {
        let candidate = row.candidate
        let tile = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(tile), ball(candidate.chip, css: "peer-party-ball"))
        gtk_box_append(ptr(tile), Gtk.label(candidate.title, css: "peer-party-name", selectable: false))
        let place = candidate.chip.machineMark ?? Localized.text("here")
        gtk_box_append(ptr(tile), Gtk.label(place, css: "peer-party-where", selectable: false))
        gtk_widget_set_halign(tile, GTK_ALIGN_CENTER)
        return wrap(tile, row: row, index: index, css: "peer-party-tile")
    }

    private func modelRow(_ row: PeerMentionRow, index: Int) -> UnsafeMutablePointer<GtkWidget> {
        let candidate = row.candidate
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        gtk_box_append(ptr(line), ball(candidate.chip, css: "peer-row-ball"))
        let text = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(text, 1)
        let title = Gtk.markupLabel(Self.highlighted(candidate.title, row.highlight), css: "row-title")
        gtk_widget_set_halign(title, GTK_ALIGN_START)
        gtk_box_append(ptr(text), title)
        let detail = candidate.takesCalls
            ? candidate.detail : PeerReading.cannotTakeCalls(machine: candidate.chip.server.name)
        let second = Gtk.label(detail, css: "row-detail", selectable: false)
        gtk_label_set_max_width_chars(op(second), 56)
        gtk_label_set_ellipsize(op(second), PANGO_ELLIPSIZE_END)
        gtk_box_append(ptr(text), second)
        gtk_box_append(ptr(line), text)
        if let slot = candidate.slot {
            let mark = Gtk.label(Localized.text("slot %@", "\(slot)"), css: "peer-slot", selectable: false)
            gtk_widget_set_valign(mark, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(line), mark)
        }
        return wrap(line, row: row, index: index, css: "peer-model-row")
    }

    private func wrap(
        _ content: UnsafeMutablePointer<GtkWidget>, row: PeerMentionRow, index: Int, css: String
    ) -> UnsafeMutablePointer<GtkWidget> {
        let item = gtk_button_new()!
        Gtk.addClass(item, "flat")
        Gtk.addClass(item, css)
        gtk_widget_set_focus_on_click(item, 0)
        if index == cursor { Gtk.addClass(item, "completion-selected") }
        if !row.candidate.takesCalls { Gtk.addClass(item, "peer-row-dim") }
        gtk_button_set_child(ptr(item), content)
        Gtk.connect(UnsafeMutableRawPointer(item), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.cursor = index
                self.onPick?(row)
            }
        }
        return item
    }

    private func ball(_ chip: PeerChip, css: String) -> UnsafeMutablePointer<GtkWidget> {
        let dot = Gtk.word("●", css: css)
        gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(dot, GTK_ALIGN_CENTER)
        Gtk.addClass(dot, ModelTint.identityClass(family: ModelTint.family(chip.model), name: chip.name))
        return dot
    }

    /// The title with the letters that matched set in the accent, as the chooser marks them.
    static func highlighted(_ title: String, _ indices: [Int]) -> String {
        let marks = Set(indices)
        var out = ""
        for (index, character) in title.enumerated() {
            let escaped = PangoMarkdown.escape(String(character))
            out += marks.contains(index)
                ? "<span foreground=\"\(MatrixTheme.palette.accent)\">\(escaped)</span>" : escaped
        }
        return out
    }
}
