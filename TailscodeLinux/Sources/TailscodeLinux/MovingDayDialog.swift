import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The window a person with a server of opencode's or Oh My Pi's own meets on the first launch
/// after the app moved to one server on each machine: what changed, every machine with where its
/// move has got to, and one press for everything the app can carry out itself. It stays over the
/// main window until it is answered, and draws Core's `MovingDay` and nothing of its own. Closing
/// it any other way (the title bar's button, the desktop's own shortcut) is the answer "Not now":
/// it is said once, and what is left to move stays in the window's own news and in Settings.
final class MovingDayDialog: @unchecked Sendable {
    nonisolated(unsafe) static var current: MovingDayDialog?

    /// Opens the window when it is owed.
    ///
    /// - Parameter pasteLink: where a row's "paste a link" goes, which is the window's own way
    ///   of adding a machine by its link.
    static func presentIfDue(
        servers: [BridgeMoveEnvironment.Server], parent: UnsafeMutablePointer<GtkWidget>?,
        pasteLink: @escaping @Sendable () -> Void
    ) {
        guard current == nil, MovingDayDesk.shared.isDue(servers: servers) else { return }
        let dialog = MovingDayDialog(pasteLink: pasteLink)
        current = dialog
        dialog.build(parent: parent)
        dialog.render(MovingDayDesk.shared.day(servers: servers))
        AppLog.write(.connection, "moving day shown")
        if let window = dialog.window { gtk_window_present(ptr(window)) }
    }

    /// The board changed: the window on screen draws it.
    static func refresh(servers: [BridgeMoveEnvironment.Server]) {
        current?.render(MovingDayDesk.shared.day(servers: servers))
    }

    /// One face of the day drawn into a window nobody sees, for a check.
    static func staged(_ day: MovingDay, desk: MovingDayDesk = .shared) -> MovingDayDialog {
        let dialog = MovingDayDialog(pasteLink: {}, desk: desk)
        dialog.build(parent: nil)
        dialog.render(day)
        return dialog
    }

    private let pasteLink: @Sendable () -> Void
    private let desk: MovingDayDesk
    private var window: UnsafeMutablePointer<GtkWidget>?
    private var content: UnsafeMutablePointer<GtkWidget>?
    private var actions: UnsafeMutablePointer<GtkWidget>?
    private var shown: MovingDay?
    private(set) var spinners = 0

    private static let escapeKey: UInt32 = 0xff1b

    private init(pasteLink: @escaping @Sendable () -> Void, desk: MovingDayDesk = .shared) {
        self.pasteLink = pasteLink
        self.desk = desk
    }

    var isOpen: Bool { window != nil }

    /// Closes the window the way the desktop does, with none of its answers pressed. A window
    /// nobody was shown is realized first: GTK closes nothing that is not.
    func closeFromOutside() {
        guard let window else { return }
        gtk_widget_realize(window)
        gtk_window_close(ptr(window))
    }

    func renderedTexts() -> [String] {
        guard let window, let child = gtk_window_get_child(ptr(window)) else { return [] }
        var texts: [String] = []
        FirstRunDialog.collect(from: child, into: &texts)
        return texts
    }

    /// The answers pinned under the rows, in the order they are drawn.
    func answerTitles() -> [String] {
        guard let actions else { return [] }
        var texts: [String] = []
        var child = gtk_widget_get_first_child(actions)
        while let current = child {
            let instance = UnsafeMutableRawPointer(current).assumingMemoryBound(to: GTypeInstance.self)
            if g_type_check_instance_is_a(instance, gtk_button_get_type()) != 0,
                let raw = gtk_button_get_label(ptr(current))
            {
                texts.append(String(cString: raw))
            }
            child = gtk_widget_get_next_sibling(current)
        }
        return texts
    }

    func destroy() {
        guard let window else { return }
        forget()
        gtk_window_destroy(ptr(window))
    }

    /// The window is going or gone: nothing is drawn into it again.
    private func forget() {
        window = nil
        content = nil
        actions = nil
        if Self.current === self { Self.current = nil }
    }

    private func build(parent: UnsafeMutablePointer<GtkWidget>?) {
        let (window, content, actions) = Dialogs.windowWithActions(title: "", parent: parent, width: 580)
        self.window = window
        self.content = content
        self.actions = actions
        gtk_window_set_deletable(ptr(window), 0)
        gtk_widget_set_halign(actions, GTK_ALIGN_FILL)
        gtk_box_set_spacing(ptr(content), 14)
        Gtk.onKey(window) { [weak self] key, _ in
            guard key == Self.escapeKey, let self, let secondary = self.shown?.secondary else { return false }
            self.answer(secondary.answer)
            return true
        }
        Gtk.observe(UnsafeMutableRawPointer(window), "close-request") { [weak self] in self?.closedFromOutside() }
    }

    /// The window is closing and none of its answers was pressed. That is "Not now": the day
    /// is owed once, so it is written down as seen and never opened over the window again.
    private func closedFromOutside() {
        guard window != nil else { return }
        AppLog.write(.connection, "moving day answered: closed")
        desk.press(.later)
        SettingsFile.capture()
        forget()
    }

    private func render(_ day: MovingDay) {
        guard day != shown, let window, let content, let actions else { return }
        shown = day
        spinners = 0
        gtk_window_set_title(ptr(window), day.title)
        Gtk.removeChildren(of: content)
        Gtk.removeChildren(of: actions)

        let emblem = Gtk.label(day.isDone ? "✓" : "◎", css: "welcome-emblem", selectable: false)
        tailscode_set_accessible_hidden(emblem, 1)
        let marks = FirstRunDialog.agentMarks(FirstRunPlan.agentMarks)
        gtk_widget_set_halign(marks, GTK_ALIGN_CENTER)
        for part in [
            Self.centered(emblem), Self.centered(Gtk.label(day.title, css: "dg-headline", wrap: true, selectable: false)),
            Self.centered(FirstRunDialog.wrapped(day.lead, css: "fr-prose")), marks,
        ] {
            gtk_box_append(ptr(content), part)
        }

        let points = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        for (index, point) in day.points.enumerated() {
            gtk_box_append(ptr(points), Self.point(point, at: index))
        }
        gtk_box_append(ptr(content), points)

        let rows = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        for row in day.rows { gtk_box_append(ptr(rows), card(row)) }
        gtk_box_append(ptr(content), rows)
        if let footnote = day.footnote {
            gtk_box_append(ptr(content), FirstRunDialog.wrapped(footnote, css: "fr-prose"))
        }
        fillActions(day, in: actions)
    }

    private static func centered(_ label: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        gtk_label_set_xalign(op(label), 0.5)
        gtk_label_set_justify(op(label), GTK_JUSTIFY_CENTER)
        gtk_widget_set_halign(label, GTK_ALIGN_CENTER)
        return label
    }

    /// The marks the other clients draw as symbols, by the point's place in the list, in glyphs
    /// every desktop font carries.
    private static func point(_ point: MovingDay.Point, at index: Int) -> UnsafeMutablePointer<GtkWidget> {
        let glyphs = ["▣", "☰", "✦"]
        let mark = Gtk.label(glyphs[index % glyphs.count], css: "md-mark", selectable: false)
        gtk_label_set_xalign(op(mark), 0.5)
        gtk_widget_set_valign(mark, GTK_ALIGN_START)
        tailscode_set_accessible_hidden(mark, 1)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_box_append(ptr(words), Gtk.label(point.title, css: "row-title", wrap: true, selectable: false))
        gtk_box_append(ptr(words), FirstRunDialog.wrapped(point.detail, css: "fr-prose"))
        gtk_widget_set_hexpand(words, 1)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        gtk_box_append(ptr(line), mark)
        gtk_box_append(ptr(line), words)
        return line
    }

    private func card(_ row: MovingDay.Row) -> UnsafeMutablePointer<GtkWidget> {
        let frame = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(frame, "card")
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_box_append(ptr(words), Gtk.label(row.title, css: "row-title", wrap: true, selectable: false))
        gtk_box_append(ptr(words), FirstRunDialog.wrapped(row.line, css: "fr-prose"))
        gtk_widget_set_hexpand(words, 1)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        gtk_box_append(ptr(line), stateMark(row))
        gtk_box_append(ptr(line), words)
        gtk_box_append(ptr(frame), line)
        if let command = row.command { gtk_box_append(ptr(frame), Self.commandLine(command)) }
        if !row.actions.isEmpty {
            let buttons = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            for action in row.actions {
                gtk_box_append(ptr(buttons), Gtk.button(action.title) { [weak self] in self?.act(action, on: row) })
            }
            gtk_box_append(ptr(frame), buttons)
        }
        return frame
    }

    private func stateMark(_ row: MovingDay.Row) -> UnsafeMutablePointer<GtkWidget> {
        if row.isBusy, let spinner = gtk_spinner_new() {
            spinners += 1
            gtk_spinner_start(op(spinner))
            gtk_widget_set_valign(spinner, GTK_ALIGN_START)
            gtk_widget_set_size_request(spinner, 22, 22)
            return spinner
        }
        let mark = Gtk.label(Self.glyph(row.state), css: "md-mark", selectable: false)
        Gtk.addClass(mark, "md-\(row.state.rawValue)")
        gtk_label_set_xalign(op(mark), 0.5)
        gtk_widget_set_valign(mark, GTK_ALIGN_START)
        tailscode_set_accessible_hidden(mark, 1)
        return mark
    }

    private static func glyph(_ state: MovingDay.State) -> String {
        switch state {
        case .looking, .running: return "◌"
        case .moved: return "✓"
        case .ready: return "→"
        case .manual: return "❯"
        case .failed: return "!"
        case .waiting: return "…"
        }
    }

    private static func commandLine(_ command: String) -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(line, "fr-command")
        let text = Gtk.label(command, css: "tool-line", wrap: true, selectable: true)
        gtk_label_set_wrap_mode(op(text), PANGO_WRAP_CHAR)
        gtk_widget_set_hexpand(text, 1)
        gtk_box_append(ptr(line), text)
        return line
    }

    /// What is under way on the left, the two answers on the right, the first of them the
    /// window's default so Return presses it.
    private func fillActions(_ day: MovingDay, in actions: UnsafeMutablePointer<GtkWidget>) {
        guard let window else { return }
        if let working = day.working {
            if let spinner = gtk_spinner_new() {
                spinners += 1
                gtk_spinner_start(op(spinner))
                gtk_box_append(ptr(actions), spinner)
            }
            gtk_box_append(ptr(actions), Gtk.label(working, css: "fr-prose", selectable: false))
        }
        let spring = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spring, 1)
        gtk_box_append(ptr(actions), spring)
        if let secondary = day.secondary {
            let other = Gtk.button(secondary.title) { [weak self] in self?.answer(secondary.answer) }
            other.answers(to: "escape", .always)
            gtk_box_append(ptr(actions), other)
        }
        guard let primary = day.primary else {
            gtk_window_set_default_widget(ptr(window), nil)
            return
        }
        let button = Gtk.button(primary.title, css: ["suggested-action"]) { [weak self] in
            self?.answer(primary.answer)
        }
        button.answers(to: "enter")
        gtk_box_append(ptr(actions), button)
        gtk_window_set_default_widget(ptr(window), button)
        gtk_widget_grab_focus(button)
    }

    private func answer(_ answer: MovingDay.Answer) {
        AppLog.write(.connection, "moving day answered: \(answer)")
        guard desk.press(answer) else { return }
        SettingsFile.capture()
        destroy()
    }

    private func act(_ action: MovingDay.RowAction, on row: MovingDay.Row) {
        switch action.act {
        case .take: desk.take(row)
        case .copyCommand:
            guard let command = row.command else { return }
            Gtk.copyToClipboard(command)
        case .pasteLink: pasteLink()
        }
    }
}
