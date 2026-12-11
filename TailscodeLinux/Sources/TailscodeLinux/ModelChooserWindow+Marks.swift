import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What a row of the chooser wears beside its name: the letters a query landed on, the star
/// that pins it, and the marks for what the model reads.
extension ModelChooserWindow {
    /// The letters the query landed on, weighted inside the name rather than beside it — a row
    /// that says why it is in the list is a row you can trust the ranking of.
    static func markup(_ row: ModelChooserRow) -> String {
        let accent = MatrixTheme.palette.accent
        let characters = Array(row.title)
        guard !row.highlight.isEmpty else { return PangoMarkdown.escape(row.title) }
        let hits = Set(row.highlight)
        var result = ""
        var run = ""
        var runHit = false
        func flush() {
            guard !run.isEmpty else { return }
            let escaped = PangoMarkdown.escape(run)
            result +=
                runHit
                ? "<span foreground=\"\(accent)\" weight=\"bold\">\(escaped)</span>" : escaped
            run = ""
        }
        for (index, character) in characters.enumerated() {
            let hit = hits.contains(index)
            if hit != runHit {
                flush()
                runHit = hit
            }
            run.append(character)
        }
        flush()
        return result
    }

    /// The star at the row's trailing edge, its own press: the row picks, the star pins. The
    /// same toggle Ctrl+S reaches from the keyboard, and both land on the model, not the row —
    /// a star follows it through every section it appears in.
    func star(_ row: ModelChooserRow) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "model-star")
        gtk_button_set_child(
            ptr(button),
            Gtk.label(row.isPinned ? "★" : "☆", css: "model-star-glyph", selectable: false))
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        Tip.set(
            button,
            Localized.text(row.isPinned ? "Unstar this model" : "Star this model"))
        if let selection = row.selection {
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.chooser.togglePin(selection)
                    self.refresh(keepingScroll: true)
                }
            }
        } else {
            gtk_widget_set_sensitive(button, 0)
        }
        return button
    }

    /// One slot per capability the catalog can differ on, in the catalog's own order, each the width
    /// of its own word down the whole list — so what a model reads forms a column, and a model that
    /// lacks one keeps the empty space rather than pulling the next mark left. A slot a model lacks
    /// still sets the word, unseen and unread, because that is its width: a size group across every
    /// row did the same and made each row added or taken away measure the whole list again.
    func capabilityMarks(_ row: ModelChooserRow) -> UnsafeMutablePointer<GtkWidget> {
        let marks = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_valign(marks, GTK_ALIGN_CENTER)
        let worn = Set(row.facts.filter(\.isCapability))
        for slot in chooser.policy.capabilitySlots {
            let mark = Gtk.label(slot.tag, css: "model-mark", selectable: false)
            gtk_label_set_ellipsize(op(mark), PANGO_ELLIPSIZE_NONE)
            gtk_label_set_xalign(op(mark), 0)
            if worn.contains(slot) {
                Tip.set(mark, slot.label)
            } else {
                gtk_widget_set_opacity(mark, 0)
                Gtk.setHidden(mark, true)
            }
            gtk_box_append(ptr(marks), mark)
        }
        return marks
    }

    static func factPill(_ fact: ModelFact) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(fact.tag, css: "model-fact", wrap: true, selectable: false)
        Gtk.fitWrap(label, to: fact.tag, ceiling: 24)
        if fact.tag.count <= Self.unbrokenTag { gtk_label_set_wrap(op(label), 0) }
        gtk_widget_set_valign(label, GTK_ALIGN_CENTER)
        Tip.set(label, fact.label)
        switch fact {
        case .local: Gtk.addClass(label, "model-fact-local")
        case .server: Gtk.addClass(label, "model-fact-server")
        case .vision, .pdf, .attachments: break
        }
        return label
    }
}
