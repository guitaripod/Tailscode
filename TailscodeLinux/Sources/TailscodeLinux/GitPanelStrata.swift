import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension GitPanel {
    /// The working tree by whose it is: this conversation's changes, each other conversation's
    /// under its name (a press goes to it), and last what no conversation's edit explains.
    static func now(
        _ strata: GitStrata, parent: UnsafeMutablePointer<GtkWidget>,
        patch: @escaping @Sendable (GitRow) async -> String?,
        openChat: (@Sendable (GitStrata.Maker) -> Void)?
    ) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.addClass(card, "usage-card")
        let heading = Gtk.label(Localized.text("NOW"), css: "git-neutral", selectable: false)
        gtk_label_set_xalign(op(heading), 0)
        gtk_box_append(ptr(card), heading)
        for group in strata.now {
            let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            Gtk.addClass(line, "git-whose")
            let mark = Gtk.label("●", css: group.tone.css, selectable: false)
            gtk_label_set_ellipsize(op(mark), PANGO_ELLIPSIZE_NONE)
            gtk_box_append(ptr(line), mark)
            let title = Gtk.label(group.title, css: "git-run-title", selectable: false)
            gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_END)
            gtk_label_set_xalign(op(title), 0)
            gtk_widget_set_hexpand(title, 1)
            gtk_box_append(ptr(line), title)
            let count = Gtk.label(group.count, css: "spend-caption", selectable: false)
            gtk_label_set_ellipsize(op(count), PANGO_ELLIPSIZE_NONE)
            gtk_box_append(ptr(line), count)
            if let maker = group.opens, let openChat {
                Gtk.addClass(line, "git-row")
                Tip.set(line, Localized.text("Open “%@”", maker.title))
                Gtk.onRelease(line) { openChat(maker) }
            }
            gtk_box_append(ptr(card), line)
            for row in group.rows {
                gtk_box_append(ptr(card), fileRow(row, parent: parent, says: true, patch: patch))
            }
        }
        return card
    }

    /// The history as layers: a line where each one begins, and under it the conversations whose
    /// commits are in it. A conversation's name opens the conversation; a commit opens its change.
    static func layers(
        _ strata: GitStrata, parent: UnsafeMutablePointer<GtkWidget>,
        commit: @escaping @Sendable (GitCommitRow) async -> String?,
        openChat: (@Sendable (GitStrata.Maker) -> Void)?
    ) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        Gtk.addClass(card, "usage-card")
        for stratum in strata.strata {
            gtk_box_append(ptr(card), line(for: stratum))
            for run in stratum.runs {
                gtk_box_append(ptr(card), runBox(run, parent: parent, commit: commit, openChat: openChat))
            }
        }
        return card
    }

    /// The line a layer begins at: a short rule, the layer's name in its own ink, and the rule
    /// carried to the edge.
    static func line(for stratum: GitStrata.Stratum) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(row, "git-stratum")
        Gtk.addClass(row, stratum.tone.css)
        let lead = gtk_separator_new(GTK_ORIENTATION_HORIZONTAL)!
        gtk_widget_set_size_request(lead, 14, -1)
        gtk_widget_set_valign(lead, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), lead)
        let name = Gtk.label(stratum.title.uppercased(), css: "git-stratum-name", selectable: false)
        gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(row), name)
        let rest = gtk_separator_new(GTK_ORIENTATION_HORIZONTAL)!
        gtk_widget_set_hexpand(rest, 1)
        gtk_widget_set_valign(rest, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), rest)
        return row
    }

    static func runBox(
        _ run: GitStrata.Run, parent: UnsafeMutablePointer<GtkWidget>,
        commit: @escaping @Sendable (GitCommitRow) async -> String?,
        openChat: (@Sendable (GitStrata.Maker) -> Void)?
    ) -> UnsafeMutablePointer<GtkWidget> {
        let box = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(head, "git-row")
        let mark = Gtk.label(
            run.maker == nil ? "○" : "◆", css: run.maker == nil ? "spend-caption" : "git-run-mark",
            selectable: false)
        gtk_label_set_ellipsize(op(mark), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_size_request(mark, 14, -1)
        gtk_box_append(ptr(head), mark)
        let title = Gtk.label(
            run.title, css: run.maker == nil ? "usage-gauge-label" : "git-run-title", selectable: false)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_END)
        gtk_label_set_xalign(op(title), 0)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(head), title)
        let trailing = Gtk.label(run.trailing, css: "spend-caption", selectable: false)
        gtk_label_set_ellipsize(op(trailing), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(head), trailing)
        tailscode_set_accessible_label(head, run.spoken)
        let parentHold = Gtk.WeakWidget(parent)
        if let maker = run.maker {
            if !run.isHere, let openChat {
                Tip.set(head, Localized.text("Open “%@”", maker.title))
                Gtk.onRelease(head) { openChat(maker) }
            }
        } else if let only = run.commits.first {
            Tip.set(head, tip(only))
            Gtk.onRelease(head) {
                Gtk.onMain {
                    guard let held = parentHold.widget else { return }
                    openCommit(only, parent: held, commit: commit)
                }
            }
        }
        gtk_box_append(ptr(box), head)
        guard run.maker != nil else { return box }

        let hidden = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_visible(hidden, 0)
        for (index, entry) in run.commits.enumerated() {
            let row = commitLine(entry, parent: parent, commit: commit)
            gtk_box_append(ptr(index < run.atRest.count ? box : hidden), row)
        }
        if let more = run.more {
            let reveal = Gtk.label(more, css: "spend-caption", selectable: false)
            gtk_label_set_xalign(op(reveal), 0)
            Gtk.margins(reveal, leading: 26)
            Gtk.addClass(reveal, "git-row")
            let hiddenHold = Gtk.WeakWidget(hidden)
            let revealHold = Gtk.WeakWidget(reveal)
            Gtk.onRelease(reveal) {
                Gtk.onMain {
                    if let hidden = hiddenHold.widget { gtk_widget_set_visible(hidden, 1) }
                    if let reveal = revealHold.widget { gtk_widget_set_visible(reveal, 0) }
                }
            }
            gtk_box_append(ptr(box), hidden)
            gtk_box_append(ptr(box), reveal)
        }
        return box
    }

    /// One commit under its conversation: what it changed and how long ago. The hash is in the
    /// hover, for the day someone needs it.
    static func commitLine(
        _ entry: GitCommitRow, parent: UnsafeMutablePointer<GtkWidget>,
        commit: @escaping @Sendable (GitCommitRow) async -> String?
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(row, "git-row")
        Gtk.margins(row, leading: 22)
        let subject = Gtk.label(GitStrata.line(entry), css: "git-commit-line", selectable: false)
        gtk_label_set_ellipsize(op(subject), PANGO_ELLIPSIZE_END)
        gtk_label_set_xalign(op(subject), 0)
        gtk_widget_set_hexpand(subject, 1)
        gtk_box_append(ptr(row), subject)
        let age = Gtk.label(entry.age, css: "spend-caption", selectable: false)
        gtk_label_set_ellipsize(op(age), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(row), age)
        Tip.set(row, tip(entry))
        let parentHold = Gtk.WeakWidget(parent)
        Gtk.onRelease(row) {
            Gtk.onMain {
                guard let held = parentHold.widget else { return }
                openCommit(entry, parent: held, commit: commit)
            }
        }
        return row
    }

    private static func tip(_ entry: GitCommitRow) -> String {
        var parts = [entry.short, entry.author, entry.age]
        if !entry.refs.isEmpty { parts.append(entry.refs.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    private static func openCommit(
        _ entry: GitCommitRow, parent: UnsafeMutablePointer<GtkWidget>,
        commit: @escaping @Sendable (GitCommitRow) async -> String?
    ) {
        GitDiffWindow.present(
            parent: parent, title: entry.subject,
            subtitle: "\(entry.short) · \(entry.author) · \(entry.age)", load: { await commit(entry) })
    }
}
