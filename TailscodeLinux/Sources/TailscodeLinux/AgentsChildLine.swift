import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// One agent a session has out — a subagent with its errand and its todos, or the background task
/// the machine carries — as the line it hangs from its session on, in the board's tree and in the
/// peek's list alike.
enum AgentsChildLine {
    static func make(_ child: AgentChild, now: Date) -> (
        widget: UnsafeMutablePointer<GtkWidget>, age: (label: UnsafeMutablePointer<GtkWidget>, since: Date)?
    ) {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(line, "agents-child")
        let mark = AgentsParts.glyph()
        let background = child.kind == .background
        AgentsParts.settleChildGlyph(mark, active: child.isActive, background: background)
        gtk_box_append(ptr(line), mark)
        let words = Gtk.label("", css: "agents-child-words", wrap: true, selectable: false)
        gtk_label_set_use_markup(op(words), 1)
        let said = child.line.isEmpty ? "" : " " + PangoMarkdown.escape(child.line)
        gtk_label_set_markup(op(words), "<b>\(PangoMarkdown.escape(child.title))</b>\(said)")
        gtk_widget_set_hexpand(words, 1)
        gtk_box_append(ptr(line), words)
        if let todos = child.todos {
            gtk_box_append(ptr(line), AgentsTodoBar.make(done: todos.done, total: todos.total))
        }
        var age: (label: UnsafeMutablePointer<GtkWidget>, since: Date)?
        if let started = child.startedAt, background {
            let label = Gtk.label(
                AgentsParts.age(started, now: now), css: "agents-elapsed", selectable: false)
            gtk_widget_set_valign(label, GTK_ALIGN_START)
            age = (label, started)
            gtk_box_append(ptr(line), label)
        }
        tailscode_set_accessible_label(
            line,
            [
                child.title, child.line,
                child.todos.map { Localized.text("%d of %d done", $0.done, $0.total) } ?? "",
            ].filter { !$0.isEmpty }.joined(separator: ", "))
        return (line, age)
    }
}

extension AgentsParts {
    /// A child's mark: breathing while it runs, held still when it is not, and never the green of a
    /// whole session's turn for a task that merely sits in the background.
    static func settleChildGlyph(
        _ label: UnsafeMutablePointer<GtkWidget>, active: Bool, background: Bool
    ) {
        let tone: ActivityTone = active ? .live : .quiet
        Gtk.setTone(label, tone.glyphCSS, from: ["glyph-running", "glyph-needs", "glyph-error", "glyph-pending"])
        let text = background ? "◔" : "○"
        guard active else {
            ActivityPulse.apply(nil, to: label)
            gtk_label_set_text(op(label), text)
            return
        }
        gtk_label_set_text(op(label), text)
        ActivityPulse.apply(
            ActivityIcon(symbol: "circle", glyph: text, tone: .live, motion: .working), to: label)
    }
}

/// Todos done of total, as a bar a person reads in a glance and a figure a screen reader reads.
enum AgentsTodoBar {
    static func make(done: Int, total: Int) -> UnsafeMutablePointer<GtkWidget> {
        let box = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_valign(box, GTK_ALIGN_CENTER)
        let bar = gtk_progress_bar_new()!
        Gtk.addClass(bar, "agents-todos")
        gtk_progress_bar_set_fraction(op(bar), total > 0 ? Double(done) / Double(total) : 0)
        gtk_widget_set_valign(bar, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(bar, 44, -1)
        tailscode_set_accessible_hidden(bar, 1)
        gtk_box_append(ptr(box), bar)
        return box
    }
}
