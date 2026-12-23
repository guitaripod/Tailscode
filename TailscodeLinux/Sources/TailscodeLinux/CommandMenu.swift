import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The menu behind the `/` chip and under `:`. It lists what this chat can be told to do, and a few
/// letters find that and anything the app does by name. It hangs from the strip the chip is on
/// rather than from the chip, which a narrow pane gives up, and from the head of a pane that has no
/// chat, and so no strip, in it.
final class CommandMenu: @unchecked Sendable {
    typealias Command = (title: String, detail: String?, action: @Sendable () -> Void)

    let chip = gtk_button_new()!
    let popover = gtk_popover_new()!
    /// The chat's own commands, read each time the menu opens.
    var commands: (() -> [Command])?
    /// Does what a row of the app's own says, once the menu is gone.
    var perform: ((KeyAction) -> Void)?
    var awaitsApproval: (() -> Bool)?
    /// Whether the pane holds a chat, whose own commands come first and which some of the app's are about.
    var hasConversation: (() -> Bool)?

    private let strip: UnsafeMutablePointer<GtkWidget>
    private let pane: UnsafeMutablePointer<GtkWidget>
    private let search = gtk_search_entry_new()!
    private let scroller = gtk_scrolled_window_new()!
    private let list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
    private var own: [Command] = []
    private var line: KeyCommandLine?
    private var answers: [KeyCommandLine.Answer] = []
    private var rows: [UnsafeMutablePointer<GtkWidget>] = []
    private var at = 0

    init(on strip: UnsafeMutablePointer<GtkWidget>, in pane: UnsafeMutablePointer<GtkWidget>) {
        self.strip = strip
        self.pane = pane
        makeChip()
        makePopover()
    }

    private func makeChip() {
        let face = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_box_append(ptr(face), gtk_label_new("/")!)
        let arrow = gtk_image_new_from_icon_name("pan-down-symbolic")!
        Gtk.addClass(arrow, "chip-arrow")
        gtk_box_append(ptr(face), arrow)
        gtk_button_set_child(ptr(chip), face)
        Gtk.addClass(chip, "chip-ctl")
        gtk_widget_set_valign(chip, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(chip, Localized.text("Commands"))
        tailscode_set_accessible_menu(chip)
        Gtk.connect(UnsafeMutableRawPointer(chip), "clicked") { [weak self] in Gtk.onMain { [weak self] in self?.open() } }
    }

    private func makePopover() {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_search_entry_set_placeholder_text(op(search), Localized.text("Type a command, or anything the app does"))
        gtk_search_entry_set_search_delay(op(search), 0)
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_max_content_height(op(scroller), 420)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_child(op(scroller), list)
        gtk_box_append(ptr(column), search)
        gtk_box_append(ptr(column), scroller)
        gtk_popover_set_child(ptr(popover), column)
        gtk_widget_set_parent(popover, strip)
        Gtk.connect(UnsafeMutableRawPointer(search), "changed") { [weak self] in self?.find() }
        Gtk.onKey(search) { [weak self] keyval, state in
            guard let self, let chord = KeyChord.canonical(keyval: keyval, state: state) else { return false }
            return self.handleKey(chord)
        }
        let hold = Gtk.WeakWidget(popover)
        Gtk.connect(UnsafeMutableRawPointer(strip), "destroy") {
            guard let popover = hold.widget, gtk_widget_get_parent(popover) != nil else { return }
            gtk_widget_unparent(popover)
        }
    }

    var isUp: Bool { gtk_widget_get_mapped(popover) != 0 }

    /// Opens at the chip, at the start of the strip while the chip is not on it, or under the head of a
    /// pane that shows no strip.
    func open() {
        let isInAChat = hasConversation?() != false
        own = isInAChat ? commands?() ?? [] : []
        line = KeyCommandLine(
            commands: own.map { KeyCommandLine.Command(name: $0.title, details: $0.detail ?? "") },
            sheet: KeySheet(keys: KeyLayer.shared.shortcuts, vim: Preferences.vimComposer, platform: .linux),
            awaitingApproval: awaitsApproval?() == true, inAConversation: isInAChat)
        gtk_editable_set_text(op(search), "")
        gtk_widget_set_size_request(search, Int32(420 * Preferences.scale(.chrome)), -1)
        find()
        var place = isInAChat ? placeOnTheStrip() : GdkRectangle(x: gtk_widget_get_width(pane) / 2, y: 0, width: 1, height: 1)
        hang(from: isInAChat ? strip : pane)
        gtk_popover_set_position(ptr(popover), isInAChat ? GTK_POS_TOP : GTK_POS_BOTTOM)
        gtk_popover_set_pointing_to(ptr(popover), &place)
        gtk_popover_popup(ptr(popover))
        gtk_widget_grab_focus(search)
    }

    private func placeOnTheStrip() -> GdkRectangle {
        let spot = Gtk.bounds(of: chip, in: strip).flatMap { gtk_widget_get_mapped(chip) != 0 ? $0 : nil }
        return GdkRectangle(x: Int32(spot?.x ?? 0), y: 0, width: Int32(spot?.width ?? 1), height: gtk_widget_get_height(strip))
    }

    private func hang(from ground: UnsafeMutablePointer<GtkWidget>) {
        guard gtk_widget_get_parent(popover) != ground else { return }
        g_object_ref(popover)
        gtk_widget_unparent(popover)
        gtk_widget_set_parent(popover, ground)
        g_object_unref(popover)
    }

    private func find() {
        guard let line else { return }
        let typed = gtk_editable_get_text(op(search)).map { String(cString: $0) } ?? ""
        let found = line.answers(to: typed)
        answers = typed.isEmpty ? found : Array(found.prefix(Self.mostAnswers))
        at = 0
        draw()
    }

    /// More than this and the letters typed are still too few to choose by.
    private static let mostAnswers = 40

    private func draw() {
        Gtk.removeChildren(of: list)
        rows = answers.enumerated().map { index, answer in
            let row = drawn(answer)
            Gtk.onRelease(row) { [weak self] in Gtk.onMain { [weak self] in self?.run(index) } }
            gtk_box_append(ptr(list), row)
            return row
        }
        if rows.isEmpty {
            gtk_box_append(
                ptr(list), Gtk.label(Localized.text("Nothing goes by that name."), css: "key-card-note", selectable: false))
        }
        light()
    }

    private func drawn(_ answer: KeyCommandLine.Answer) -> UnsafeMutablePointer<GtkWidget> {
        let title: String
        let detail: String?
        var legend: KeyLegend?
        switch answer {
        case .command(let index): (title, detail) = (own[index].title, own[index].detail)
        case .action(let row): (title, detail, legend) = (row.title, nil, row.legends.first)
        }
        let row = Gtk.groupBox(
            GTK_ORIENTATION_HORIZONTAL, spacing: 12,
            spoken: [title, detail, legend?.spoken].compactMap { $0 }.joined(separator: ", "))
        Gtk.addClass(row, "key-sheet-row")
        Gtk.addClass(row, "key-sheet-does")
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(words, 1)
        gtk_box_append(ptr(words), Gtk.label(title, css: "row-title", selectable: false))
        if let detail, !detail.isEmpty {
            let note = Gtk.label(detail, css: "row-detail", selectable: false)
            gtk_label_set_max_width_chars(op(note), 72)
            gtk_box_append(ptr(words), note)
        }
        gtk_box_append(ptr(row), words)
        if let legend {
            let caps = Keycaps.legend(legend)
            gtk_widget_set_valign(caps, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(row), caps)
        }
        return row
    }

    /// Marks the chosen row, keeps it in sight and tells a screen reader which it is, because the
    /// keyboard stays in the field.
    private func light() {
        for (index, row) in rows.enumerated() {
            if index == at { Gtk.addClass(row, "key-sheet-on") } else { Gtk.removeClass(row, "key-sheet-on") }
        }
        guard rows.indices.contains(at) else { return }
        tailscode_set_accessible_active(search, rows[at])
        let hold = Gtk.WeakWidget(rows[at])
        Gtk.beforePaint { [weak self] in
            guard let self, let row = hold.widget, gtk_widget_get_mapped(row) != 0,
                let viewport = gtk_scrolled_window_get_child(op(self.scroller))
            else { return }
            gtk_viewport_scroll_to(op(viewport), row, nil)
        }
    }

    private func handleKey(_ chord: KeyChord) -> Bool {
        let letter = chord.control ? Keymap.scalar(chord.keyval) : nil
        switch chord.keyval {
        case Keymap.escape: gtk_popover_popdown(ptr(popover))
        case Keymap.enter: run(at)
        case Keymap.down: step(1)
        case Keymap.up: step(-1)
        case Keymap.tab: step(chord.shift ? -1 : 1)
        case _ where letter == "n" || letter == "j": step(1)
        case _ where letter == "p" || letter == "k": step(-1)
        default: return false
        }
        return true
    }

    private func step(_ by: Int) {
        guard !rows.isEmpty else { return }
        at = (at + by + rows.count) % rows.count
        light()
    }

    private func run(_ index: Int) {
        guard answers.indices.contains(index) else { return }
        let answer = answers[index]
        gtk_popover_popdown(ptr(popover))
        switch answer {
        case .command(let index): own[index].action()
        case .action(let row): row.action.map { perform?($0) }
        }
    }

    /// What the menu is showing, for a check.
    var reading: String {
        let chosen: String
        switch answers.indices.contains(at) ? answers[at] : nil {
        case .command(let index): chosen = own[index].title
        case .action(let row): chosen = row.id
        case nil: chosen = "-"
        }
        return "up=\(isUp) rows=\(rows.count) chosen=\(chosen)"
    }
}
