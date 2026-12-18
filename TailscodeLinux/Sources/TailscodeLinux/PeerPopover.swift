import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The list an `@` opens over the prompt box (docs/model-swarm.md §3.1): `@` alone is the party as
/// one row of balls, letters are at most four model rows, each the house ball, the title and a
/// second line of model, door and machine, with `slot n` at the trailing edge, and below them the
/// project's files the letters find. It paints and it walks; what it shows is `PeerMention`'s and
/// the file shelf's, and a pick is handed back.
final class PeerPopover: @unchecked Sendable {
    /// One row of the list: a model or a project file.
    enum Pick: Equatable {
        case peer(PeerMentionRow)
        case file(MentionEntry)
    }

    private let anchor: UnsafeMutablePointer<GtkWidget>
    private var popover: UnsafeMutablePointer<GtkWidget>?
    private var answer = PeerMentionAnswer.empty
    private var files = MentionAnswer(sections: [])
    private var filesNote: String?
    private var filesWalking = false
    private var choices: [PeerMentionRow] = []
    private var fileRows: [MentionRow] = []
    private var rows: [UnsafeMutablePointer<GtkWidget>] = []
    private(set) var cursor = 0
    var onPick: ((PeerMentionRow) -> Void)?
    var onPickFile: ((MentionEntry) -> Void)?

    init(anchor: UnsafeMutablePointer<GtkWidget>) {
        self.anchor = anchor
    }

    var isShown: Bool { popover.map { gtk_widget_get_visible($0) != 0 } ?? false }

    var selected: PeerMentionRow? { choices.indices.contains(cursor) ? choices[cursor] : nil }

    /// The row under the cursor, a model or a file.
    var selectedPick: Pick? {
        if let selected { return .peer(selected) }
        let index = cursor - choices.count
        return fileRows.indices.contains(index) ? .file(fileRows[index].entry) : nil
    }

    /// What the list says right now, for the harness: the rows, the dimmed ones marked.
    var reading: String {
        guard isShown else { return "hidden" }
        if answer.leadCannotLead { return "cannot-lead" }
        let models = choices.enumerated().map { index, row in
            (index == cursor ? ">" : "") + row.candidate.title + Self.mark(row.candidate.tone)
        }
        let paths = fileRows.enumerated().map { index, row in
            (choices.count + index == cursor ? ">" : "") + "file:" + row.entry.path
        }
        return (models + paths + (filesNote.map { ["note:" + $0] } ?? [])).joined(separator: ",")
    }

    /// - Parameter files: the project's files the letters find, drawn below the models.
    /// - Parameter note: what the files part says while a folder is still being read.
    /// - Parameter walking: the letters walk into a folder, so a row need not name its folder.
    func show(
        _ answer: PeerMentionAnswer, files: MentionAnswer = MentionAnswer(sections: []), note: String? = nil,
        walking: Bool = false
    ) {
        let keep = selectedPick
        self.answer = answer
        self.files = files
        filesNote = note
        filesWalking = walking
        choices = answer.party + answer.models
        fileRows = files.rows
        cursor = keep.flatMap(index(of:)) ?? 0
        guard !choices.isEmpty || !fileRows.isEmpty || note != nil || answer.leadCannotLead else {
            dismiss()
            return
        }
        paint()
    }

    /// Where a row kept from the last showing stands in this one, so the cursor stays on it.
    private func index(of pick: Pick) -> Int? {
        switch pick {
        case .peer(let kept): return choices.firstIndex { $0.candidate == kept.candidate }
        case .file(let kept): return fileRows.firstIndex { $0.entry == kept }.map { choices.count + $0 }
        }
    }

    func move(by delta: Int) {
        let count = choices.count + fileRows.count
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
        paintFiles(into: column)
        gtk_popover_set_child(ptr(popover), column)
        gtk_popover_popup(ptr(popover))
    }

    /// The files part: each section the shelf answered under its title, a folder's rows naming
    /// their folder unless the letters already walk into one, and the note while one is read.
    private func paintFiles(into column: UnsafeMutablePointer<GtkWidget>) {
        let walking = filesWalking
        var index = choices.count
        for section in files.sections where !section.rows.isEmpty {
            gtk_box_append(
                ptr(column), Gtk.label(MentionWords.title(section.title), css: "peer-section", selectable: false))
            for row in section.rows {
                let item = fileRow(row, index: index, showsFolder: !walking)
                rows.append(item)
                gtk_box_append(ptr(column), item)
                index += 1
            }
        }
        if let filesNote {
            gtk_box_append(ptr(column), Gtk.label(filesNote, css: "row-detail", selectable: false))
        }
    }

    private func fileRow(_ row: MentionRow, index: Int, showsFolder: Bool) -> UnsafeMutablePointer<GtkWidget> {
        let entry = row.entry
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let name = entry.isDirectory ? entry.name + "/" : entry.name
        let title = Gtk.markupLabel(Self.highlighted(name, row.highlight), css: "row-title")
        gtk_widget_set_halign(title, GTK_ALIGN_START)
        gtk_box_append(ptr(line), title)
        if showsFolder, !entry.folder.isEmpty {
            let folder = Gtk.label(entry.folder, css: "row-detail", selectable: false)
            gtk_label_set_max_width_chars(op(folder), 40)
            gtk_label_set_ellipsize(op(folder), PANGO_ELLIPSIZE_START)
            gtk_widget_set_hexpand(folder, 1)
            gtk_widget_set_halign(folder, GTK_ALIGN_END)
            gtk_box_append(ptr(line), folder)
        }
        if row.changed {
            gtk_box_append(ptr(line), Gtk.label(MentionWords.changed, css: "peer-slot", selectable: false))
        }
        let item = gtk_button_new()!
        Gtk.addClass(item, "flat")
        Gtk.addClass(item, "peer-file-row")
        gtk_widget_set_focus_on_click(item, 0)
        if index == cursor { Gtk.addClass(item, "completion-selected") }
        gtk_button_set_child(ptr(item), line)
        Gtk.connect(UnsafeMutableRawPointer(item), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.cursor = index
                self.onPickFile?(entry)
            }
        }
        return item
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

    /// The harness's mark for a row's tone: dimmed, refused or limited.
    private static func mark(_ tone: PeerCandidate.Tone) -> String {
        switch tone {
        case .plain: return ""
        case .dimmed: return "(dim)"
        case .refused: return "(refused)"
        case .warning: return "(limited)"
        }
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
        let second = Gtk.label(candidate.note(), css: "row-detail", selectable: false)
        switch candidate.tone {
        case .refused: Gtk.addClass(second, "peer-row-refused")
        case .warning: Gtk.addClass(second, "peer-row-limited")
        case .plain, .dimmed: break
        }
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
        if !row.candidate.pickable { Gtk.addClass(item, "peer-row-dim") }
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
