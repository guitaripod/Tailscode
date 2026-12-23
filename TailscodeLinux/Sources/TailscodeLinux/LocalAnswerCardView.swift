import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Core's `LocalAnswerCard` drawn: what is missing, the one line to paste, and what happens to the
/// words meanwhile. It has no ground of its own, because it stands on three: over a prompt box, in an
/// empty pane's welcome and on a sheet.
///
/// Its presses are made again only when they are other presses, so the keyboard stays on Copy while
/// the words around it move.
final class LocalAnswerCardView: @unchecked Sendable {
    let widget = Gtk.groupBox(GTK_ORIENTATION_VERTICAL, spacing: 8, spoken: "")
    private let title = Gtk.label("", css: "step-title", wrap: true, selectable: false)
    private let detail = LocalAnswerCardView.sentence()
    private let presses = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
    private let footRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
    private let spinner = gtk_spinner_new()!
    private let foot = LocalAnswerCardView.sentence()
    private var first: Gtk.WeakWidget?
    private(set) var shown: LocalAnswerCard?

    /// - Parameter onClose: puts the card away, where it stands over something.
    init(onClose: (@Sendable () -> Void)? = nil) {
        g_object_ref_sink(widget)
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(head), title)
        if let onClose {
            let close = Gtk.button("✕", css: ["flat", "carry-chip-clear"]) { Gtk.onMain { onClose() } }
            tailscode_set_accessible_label(close, Localized.text("Close"))
            Tip.set(close, Localized.text("Close"))
            gtk_widget_set_valign(close, GTK_ALIGN_START)
            gtk_box_append(ptr(head), close)
        }
        tailscode_set_accessible_hidden(spinner, 1)
        gtk_widget_set_valign(spinner, GTK_ALIGN_START)
        for part in [spinner, foot] { gtk_box_append(ptr(footRow), part) }
        for part in [head, detail, presses, footRow] { gtk_box_append(ptr(widget), part) }
    }

    convenience init(showing card: LocalAnswerCard) {
        self.init()
        show(card)
    }

    deinit { g_object_unref(widget) }

    func show(_ card: LocalAnswerCard) {
        guard card != shown else { return }
        let pressesMoved = card.command != shown?.command || card.buttons != shown?.buttons
        shown = card
        tailscode_set_accessible_label(widget, card.title)
        gtk_label_set_text(op(title), card.title)
        gtk_label_set_text(op(detail), card.detail ?? "")
        gtk_widget_set_visible(detail, card.detail == nil ? 0 : 1)
        gtk_label_set_text(op(foot), card.foot ?? "")
        gtk_widget_set_visible(foot, card.foot == nil ? 0 : 1)
        gtk_widget_set_visible(spinner, card.isWaiting ? 1 : 0)
        gtk_spinner_set_spinning(op(spinner), card.isWaiting ? 1 : 0)
        gtk_widget_set_visible(footRow, card.foot != nil || card.isWaiting ? 1 : 0)
        if pressesMoved { drawPresses(card) }
    }

    var hasPress: Bool { first?.widget != nil }

    /// Gives the keyboard to the first thing there is to press, where the card is all its window shows:
    /// left to itself GTK picks the line and marks every word of it.
    func takeKeyboard() {
        guard let first = first?.widget else { return }
        gtk_widget_grab_focus(first)
    }

    /// The line has its own Copy at its end, and whatever else can be pressed stands under it.
    private func drawPresses(_ card: LocalAnswerCard) {
        Gtk.removeChildren(of: presses)
        first = nil
        gtk_widget_set_visible(presses, card.buttons.isEmpty ? 0 : 1)
        var buttons = card.buttons
        if let command = card.command, !buttons.isEmpty {
            gtk_box_append(ptr(presses), line(command, copy: buttons.removeFirst()))
        }
        guard !buttons.isEmpty else { return }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        for button in buttons { gtk_box_append(ptr(row), press(button, css: [])) }
        gtk_box_append(ptr(presses), row)
    }

    private func line(_ command: String, copy: LocalAnswerCard.Button) -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(line, "fr-command")
        let text = Gtk.label(command, css: "tool-line", wrap: true, selectable: true)
        gtk_label_set_max_width_chars(op(text), 72)
        gtk_widget_set_hexpand(text, 1)
        gtk_box_append(ptr(line), text)
        let button = press(copy, css: ["suggested-action"])
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(line), button)
        return line
    }

    private func press(_ button: LocalAnswerCard.Button, css: [String]) -> UnsafeMutablePointer<GtkWidget> {
        let press = button.press
        let made = Gtk.button(button.title, css: css) { Gtk.onMain { LocalAnswerDesk.shared.press(press) } }
        if first == nil { first = Gtk.WeakWidget(made) }
        return made
    }

    private static func sentence() -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label("", css: "fr-prose", wrap: true, selectable: false)
        gtk_label_set_max_width_chars(op(label), 72)
        return label
    }
}
