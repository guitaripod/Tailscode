import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The list an `@` opens over the prompt box (docs/model-swarm.md §3.1): `@` alone is the party as
/// one row of creatures, letters are at most four model rows, each its maker's creature, the title and a
/// second line of model, door and machine, with `slot n` at the trailing edge, then the person's other
/// chats (docs/chat-links.md §3) and the project's files the letters find, the files first when the
/// letters begin one's name. It paints and it walks; what it shows is `PeerMention`'s and the file
/// shelf's, and a pick is handed back.
final class PeerPopover: @unchecked Sendable {
    /// One row of the list: a model, a chat or a project file.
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
    private var filesLead = false
    private var picks: [Pick] = []
    private var rows: [UnsafeMutablePointer<GtkWidget>] = []
    private(set) var cursor = 0
    var onPick: ((PeerMentionRow) -> Void)?
    var onPickFile: ((MentionEntry) -> Void)?

    init(anchor: UnsafeMutablePointer<GtkWidget>) {
        self.anchor = anchor
    }

    var isShown: Bool { popover.map { gtk_widget_get_visible($0) != 0 } ?? false }

    /// The row under the cursor, a model, a chat or a file.
    var selectedPick: Pick? { picks.indices.contains(cursor) ? picks[cursor] : nil }

    /// What the list says right now, for the harness: the rows, the dimmed ones marked.
    var reading: String {
        guard isShown else { return "hidden" }
        if answer.leadCannotLead { return "cannot-lead" }
        let words = picks.enumerated().map { index, pick -> String in
            let cursor = index == self.cursor ? ">" : ""
            switch pick {
            case .peer(let row):
                let kind = row.candidate.chip.chat == nil ? "" : "chat:"
                return cursor + kind + row.candidate.title + Self.mark(row.candidate.tone)
            case .file(let entry): return cursor + "file:" + entry.path
            }
        }
        return (words + (filesNote.map { ["note:" + $0] } ?? [])).joined(separator: ",")
    }

    /// - Parameter files: the project's files the letters find, drawn below the models and the chats.
    /// - Parameter note: what the files part says while a folder is still being read.
    /// - Parameter walking: the letters walk into a folder, so a row need not name its folder.
    /// - Parameter filesLead: the files stand above the chats, because the letters begin one's name.
    func show(
        _ answer: PeerMentionAnswer, files: MentionAnswer = MentionAnswer(sections: []), note: String? = nil,
        walking: Bool = false, filesLead: Bool = false
    ) {
        let keep = selectedPick
        self.answer = answer
        self.files = files
        filesNote = note
        filesWalking = walking
        self.filesLead = filesLead
        let paths = files.rows.map { Pick.file($0.entry) }
        let chats = answer.chats.map(Pick.peer)
        picks = (answer.party + answer.models).map(Pick.peer) + (filesLead ? paths + chats : chats + paths)
        cursor = keep.flatMap(index(of:)) ?? 0
        guard !picks.isEmpty || note != nil || answer.leadCannotLead else {
            dismiss()
            return
        }
        paint()
    }

    /// Where a row kept from the last showing stands in this one, so the cursor stays on it.
    private func index(of pick: Pick) -> Int? {
        picks.firstIndex { other in
            switch (pick, other) {
            case (.peer(let kept), .peer(let row)): return row.candidate == kept.candidate
            case (.file(let kept), .file(let entry)): return entry == kept
            default: return false
            }
        }
    }

    func move(by delta: Int) {
        guard !picks.isEmpty else { return }
        cursor = ((cursor + delta) % picks.count + picks.count) % picks.count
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
        if filesLead {
            paintFiles(into: column)
            paintChats(into: column)
        } else {
            paintChats(into: column)
            paintFiles(into: column)
        }
        gtk_popover_set_child(ptr(popover), column)
        gtk_popover_popup(ptr(popover))
        gtk_popover_present(ptr(popover))
    }

    /// The person's other chats: the ones the letters find, or with none the ones at work or moved
    /// last.
    private func paintChats(into column: UnsafeMutablePointer<GtkWidget>) {
        guard !answer.chats.isEmpty else { return }
        gtk_box_append(ptr(column), Gtk.label(Localized.text("Chats"), css: "peer-section", selectable: false))
        for row in answer.chats {
            let item = modelRow(row, index: rows.count)
            rows.append(item)
            gtk_box_append(ptr(column), item)
        }
    }

    /// The files part: each section the shelf answered under its title, a folder's rows naming
    /// their folder unless the letters already walk into one, and the note while one is read.
    private func paintFiles(into column: UnsafeMutablePointer<GtkWidget>) {
        let walking = filesWalking
        for section in files.sections where !section.rows.isEmpty {
            gtk_box_append(
                ptr(column), Gtk.label(MentionWords.title(section.title), css: "peer-section", selectable: false))
            for row in section.rows {
                let item = fileRow(row, index: rows.count, showsFolder: !walking)
                rows.append(item)
                gtk_box_append(ptr(column), item)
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
        gtk_box_append(ptr(tile), PeerFace.widget(candidate.chip, side: 24))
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
        if let standing = candidate.standing {
            gtk_box_append(
                ptr(line),
                PeerFace.chat(
                    model: candidate.chip.model, name: candidate.chip.faceName, side: 20, working: standing.working))
        } else {
            gtk_box_append(ptr(line), PeerFace.widget(candidate.chip, side: 20))
        }
        let text = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(text, 1)
        let title = Gtk.markupLabel(Self.highlighted(candidate.title, row.highlight), css: "row-title")
        gtk_widget_set_halign(title, GTK_ALIGN_START)
        gtk_label_set_max_width_chars(op(title), 56)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_END)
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
