import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The sheet under `?`, over the whole window: every key there is, and with a few letters typed, a
/// way to do anything the app does by its name.
final class KeySheetPanel: @unchecked Sendable {
    let widget = gtk_overlay_new()!
    /// Does what a chosen row says, once the sheet is gone and the keyboard is back where it was.
    var perform: ((KeyAction) -> Void)?
    /// Opens the page where keys are changed.
    var changeKeys: (() -> Void)?

    private let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let search = gtk_search_entry_new()!
    private let scroller = gtk_scrolled_window_new()!
    private let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let capsSwitch = gtk_switch_new()!
    private lazy var change = Gtk.button(Localized.text("Change keys…"), css: ["flat", "key-sheet-change"]) { [weak self] in
        Gtk.onMain { [weak self] in
            self?.close()
            self?.changeKeys?()
        }
    }
    private var sheet: KeySheet?
    private var grid = KeySheetGrid([], columns: 1)
    private var place: KeySheetGrid.Place?
    private var answers: [KeySheet.Row] = []
    private var answerAt = 0
    private var rows: [String: UnsafeMutablePointer<GtkWidget>] = [:]
    private var lit: Gtk.WeakWidget?
    private var before: Gtk.WeakWidget?
    private var width: Int32 = 0
    private var cardWidth: Int32 = 0
    private(set) var isUp = false

    init() {
        let scrim = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(scrim, "key-sheet-scrim")
        gtk_overlay_set_child(op(widget), scrim)
        Gtk.onRelease(scrim) { [weak self] in Gtk.onMain { [weak self] in self?.close() } }
        gtk_overlay_add_overlay(op(widget), makeCard())
        gtk_widget_set_visible(widget, 0)
        let watch = Gtk.widthWatch()
        gtk_overlay_add_overlay(op(widget), watch)
        Gtk.onAreaResize(watch) { [weak self] width, _ in
            Gtk.onMain { [weak self] in
                guard let self, self.isUp, width != self.width else { return }
                self.width = width
                self.draw()
            }
        }
    }

    private func makeCard() -> UnsafeMutablePointer<GtkWidget> {
        Gtk.addClass(card, "key-sheet")
        gtk_widget_set_halign(card, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(card, GTK_ALIGN_CENTER)
        Gtk.margins(card, 28)
        Gtk.addClass(search, "key-sheet-search")
        gtk_search_entry_set_placeholder_text(op(search), Localized.text("Do anything by name, or look up a key"))
        Gtk.connect(UnsafeMutableRawPointer(search), "changed") { [weak self] in self?.typed() }
        gtk_box_append(ptr(card), search)
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_propagate_natural_width(op(scroller), 1)
        gtk_scrolled_window_set_child(op(scroller), body)
        gtk_box_append(ptr(card), scroller)
        gtk_box_append(ptr(card), Gtk.hairline())
        gtk_box_append(ptr(card), makeFoot())
        return card
    }

    /// The two things a person does about keys once they have read them: have them shown on the
    /// controls, and change them.
    private func makeFoot() -> UnsafeMutablePointer<GtkWidget> {
        let foot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        Gtk.addClass(foot, "key-sheet-foot")
        let words = Gtk.label(
            Localized.text("Arrows choose, Enter does it, Esc closes"), css: "key-card-note", selectable: false)
        gtk_widget_set_hexpand(words, 1)
        gtk_box_append(ptr(foot), words)
        gtk_box_append(ptr(foot), Gtk.label(Localized.text("Show keys on controls"), css: "key-card-title", selectable: false))
        gtk_widget_set_valign(capsSwitch, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(capsSwitch, Localized.text("Show keys on controls"))
        Gtk.onNotify(UnsafeMutableRawPointer(capsSwitch), property: "active") { [weak self] in
            guard let self else { return }
            KeyLayer.shared.showCaps(gtk_switch_get_active(op(self.capsSwitch)) != 0)
        }
        gtk_box_append(ptr(foot), capsSwitch)
        gtk_box_append(ptr(foot), change)
        return foot
    }

    func open(_ sheet: KeySheet, in window: UnsafeMutablePointer<GtkWidget>) {
        self.sheet = sheet
        before = tailscode_key_focus(window).map(Gtk.WeakWidget.init)
        isUp = true
        width = gtk_widget_get_width(window)
        place = nil
        gtk_editable_set_text(op(search), "")
        gtk_switch_set_active(op(capsSwitch), Preferences.showsKeys ? 1 : 0)
        gtk_scrolled_window_set_max_content_height(op(scroller), max(240, gtk_widget_get_height(window) - 190))
        draw()
        gtk_widget_set_visible(widget, 1)
        gtk_widget_grab_focus(search)
        KeyLayer.shared.refresh()
    }

    /// Takes the sheet away and gives the keyboard back to what had it.
    func close() {
        guard isUp else { return }
        isUp = false
        gtk_widget_set_visible(widget, 0)
        if let before = before?.widget, gtk_widget_get_mapped(before) != 0 { gtk_widget_grab_focus(before) }
        before = nil
        Gtk.removeChildren(of: body)
        rows = [:]
        KeyLayer.shared.refresh()
    }

    /// A key while the sheet is up: whether it was taken. The rest is typed into the search field.
    func handleKey(_ chord: KeyChord) -> Bool {
        if chord.keyval == Keymap.escape {
            close()
            return true
        }
        if chord.keyval == Keymap.question, query.isEmpty || chord.control {
            close()
            return true
        }
        if chord.keyval == Keymap.tab {
            goOn(back: chord.shift)
            return true
        }
        if isAtTheFoot {
            if chord.keyval == Keymap.enter || chord.keyval == 0x20 { return false }
            gtk_widget_grab_focus(search)
        }
        if chord.keyval == Keymap.enter {
            run(chosen)
            return true
        }
        let letter = chord.control ? Keymap.scalar(chord.keyval) : nil
        switch chord.keyval {
        case Keymap.down: step(.down)
        case Keymap.up: step(.up)
        case Keymap.left where query.isEmpty: step(.left)
        case Keymap.right where query.isEmpty: step(.right)
        case _ where letter == "n" || letter == "j": step(.down)
        case _ where letter == "p" || letter == "k": step(.up)
        default: return false
        }
        return true
    }

    /// Tab goes from the search to the two things at the foot and round again, never out to the window under the
    /// sheet. What stands at the foot is pressed as it is anywhere else, by Enter or Space.
    private func goOn(back: Bool) {
        let places = [search, capsSwitch, change]
        let here = places.dropFirst().firstIndex { gtk_widget_has_focus($0) != 0 } ?? 0
        let next = places[(here + (back ? places.count - 1 : 1)) % places.count]
        if let root = gtk_widget_get_root(widget) { gtk_window_set_focus_visible(ptr(UnsafeMutableRawPointer(root)), 1) }
        gtk_widget_grab_focus(next)
    }

    private var isAtTheFoot: Bool { gtk_widget_has_focus(capsSwitch) != 0 || gtk_widget_has_focus(change) != 0 }

    private var query: String {
        gtk_editable_get_text(op(search)).map { String(cString: $0) }?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    private var chosen: KeySheet.Row? {
        guard query.isEmpty else { return answers.indices.contains(answerAt) ? answers[answerAt] : nil }
        return place.flatMap(grid.row(at:))
    }

    private func step(_ step: KeySheetGrid.Step) {
        if query.isEmpty {
            place = grid.step(step, from: place)
        } else {
            answerAt = max(0, min(answers.count - 1, answerAt + (step == .up ? -1 : 1)))
        }
        light()
    }

    private func run(_ row: KeySheet.Row?) {
        guard let action = row?.action else { return }
        close()
        guard action != .toggleHelp else { return }
        perform?(action)
    }

    private func typed() {
        guard isUp else { return }
        draw()
        if let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller)) { gtk_adjustment_set_value(adjustment, 0) }
    }

    private func draw() {
        guard let sheet else { return }
        Gtk.removeChildren(of: body)
        rows = [:]
        lit = nil
        let scale = Preferences.scale(.chrome)
        let room = Double(width) - 56
        if query.isEmpty {
            gtk_box_append(ptr(body), fittedColumns(of: sheet, in: room, scale: scale))
            if let at = place, grid.row(at: at) == nil { place = nil }
            gtk_widget_set_size_request(card, cardWidth, -1)
        } else {
            answers = Array(sheet.found(query).prefix(Self.mostAnswers))
            answerAt = 0
            cardWidth = Int32(min(room, 760 * scale))
            gtk_widget_set_size_request(card, cardWidth, -1)
            gtk_box_append(ptr(body), drawnAnswers())
        }
        light()
    }

    /// More answers than this and the words typed are still too few to choose by.
    private static let mostAnswers = 60

    /// The sheet in as many columns as there is room for. A line that cannot be told in the width
    /// that leaves takes a column away rather than push the sheet past the window's edges.
    private func fittedColumns(of sheet: KeySheet, in room: Double, scale: Double) -> UnsafeMutablePointer<GtkWidget> {
        var columns = max(1, min(4, Int(room / (400 * scale))))
        while true {
            grid = KeySheetGrid(sheet.sections, columns: columns)
            cardWidth = Int32(min(room, Double(grid.columns.count) * 440 * scale))
            let drawn = drawnColumns()
            var least: Int32 = 0
            gtk_widget_measure(drawn, GTK_ORIENTATION_HORIZONTAL, -1, &least, nil, nil, nil)
            guard least > cardWidth, columns > 1 else { return drawn }
            g_object_ref_sink(drawn)
            g_object_unref(drawn)
            rows = [:]
            columns -= 1
        }
    }

    private func drawnColumns() -> UnsafeMutablePointer<GtkWidget> {
        let gap: Int32 = 26
        let across = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: gap)
        gtk_box_set_homogeneous(ptr(across), 1)
        Gtk.addClass(across, "key-sheet-body")
        let count = Int32(grid.columns.count)
        let room = (cardWidth - 22 - gap * (count - 1)) / max(1, count)
        for sections in grid.columns {
            let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            gtk_widget_set_valign(column, GTK_ALIGN_START)
            for section in sections {
                gtk_box_append(ptr(column), Gtk.label(section.title, css: "key-sheet-head", selectable: false))
                for row in section.rows {
                    gtk_box_append(ptr(column), drawn(row, legends: row.action == nil ? 4 : 3, group: nil, in: room))
                }
            }
            gtk_box_append(ptr(across), column)
        }
        return across
    }

    private func drawnAnswers() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(column, "key-sheet-body")
        if answers.isEmpty {
            gtk_box_append(
                ptr(column), Gtk.label(Localized.text("Nothing goes by that name."), css: "key-card-note", selectable: false))
        }
        for row in answers { gtk_box_append(ptr(column), drawn(row, legends: 6, group: row.group, in: cardWidth - 22)) }
        return column
    }

    /// One line, with as many of its keys as leave the name whole. The first one always shows, and
    /// a line that only says what keys mean shows them all.
    private func drawn(
        _ row: KeySheet.Row, legends most: Int, group: String?, in room: Int32
    ) -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.groupBox(
            GTK_ORIENTATION_HORIZONTAL, spacing: 10,
            spoken: ([row.title] + row.legends.map(\.spoken)).joined(separator: ", "))
        Gtk.addClass(line, "key-sheet-row")
        let title = Gtk.label(row.title, css: "key-card-title", selectable: false)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_NONE)
        gtk_label_set_wrap(op(title), 1)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(line), title)
        if let group { gtk_box_append(ptr(line), Gtk.label(group, css: "key-card-note", selectable: false)) }
        let keys = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(line), keys)
        for (index, legend) in row.legends.prefix(most).enumerated() {
            let caps = Keycaps.legend(legend)
            gtk_box_append(ptr(keys), caps)
            guard index > 0, row.action != nil, ChatPane.naturalWidth(line) + 16 > room else { continue }
            gtk_box_remove(ptr(keys), caps)
            break
        }
        rows[row.id] = line
        guard row.action != nil else { return line }
        Gtk.addClass(line, "key-sheet-does")
        Gtk.onRelease(line) { [weak self] in Gtk.onMain { [weak self] in self?.run(row) } }
        return line
    }

    /// Marks the chosen row and keeps it in sight.
    private func light() {
        if let widget = lit?.widget { Gtk.removeClass(widget, "key-sheet-on") }
        lit = nil
        guard let id = chosen?.id, let widget = rows[id] else { return }
        Gtk.addClass(widget, "key-sheet-on")
        lit = Gtk.WeakWidget(widget)
        Gtk.beforePaint { [weak self] in
            guard let self, let widget = self.lit?.widget, gtk_widget_get_mapped(widget) != 0,
                let viewport = gtk_scrolled_window_get_child(op(self.scroller))
            else { return }
            gtk_viewport_scroll_to(op(viewport), widget, nil)
        }
    }

    /// What the sheet is showing, for a check.
    var reading: String {
        let shown = query.isEmpty ? grid.columns.map { "\($0.flatMap(\.rows).count)" }.joined(separator: "+") : "\(answers.count)"
        return "up=\(isUp) query=\(query) rows=\(shown) chosen=\(chosen?.id ?? "-")"
    }
}
