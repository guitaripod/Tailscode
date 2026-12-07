import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What shipped that says the words in the filter, shown under the box while it is typed in: the
/// commits slide in once the typing pauses, the person's model reads them once it settles, and its
/// pick rises to the top with its sentence. It is a card of its own above the list rather than rows
/// inside it, so the list keeps patching only what moved and the card can come and go without
/// touching a row of it.
final class ShippedPeek: @unchecked Sendable {
    /// How many commits the card shows; the rest are a Return away.
    static let shownRows = 3

    let widget = gtk_revealer_new()!
    private let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let title = Gtk.label("", css: "section-header", selectable: false)
    private let spark = Gtk.label("\u{2726}", css: "shipped-spark", selectable: false)
    private let note = Gtk.label("", css: "shipped-why", selectable: false)
    private let rows = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let foot = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private var drawn: ShippedLive.Face?
    private var drawnRows: [String] = []

    var onOpen: @Sendable (String, String) -> Void = { _, _ in }
    var onMore: @Sendable () -> Void = {}
    var onAccept: @Sendable () -> Void = {}
    var onDecline: @Sendable () -> Void = {}
    var onSetUp: @Sendable () -> Void = {}
    var onDeclineInvite: @Sendable () -> Void = {}

    init() {
        gtk_revealer_set_transition_type(op(widget), GTK_REVEALER_TRANSITION_TYPE_SLIDE_DOWN)
        gtk_revealer_set_transition_duration(op(widget), 200)
        gtk_revealer_set_reveal_child(op(widget), 0)
        Gtk.addClass(card, "shipped-peek")
        Gtk.margins(card, top: 2, bottom: 6, leading: 6, trailing: 6)

        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.margins(head, top: 6, bottom: 2, leading: 10, trailing: 10)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(head), title)
        let said = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_widget_set_hexpand(said, 1)
        gtk_widget_set_halign(said, GTK_ALIGN_END)
        gtk_label_set_ellipsize(op(note), PANGO_ELLIPSIZE_END)
        gtk_label_set_xalign(op(note), 1)
        gtk_box_append(ptr(said), spark)
        gtk_box_append(ptr(said), note)
        gtk_box_append(ptr(head), said)

        gtk_box_append(ptr(card), head)
        gtk_box_append(ptr(card), rows)
        gtk_box_append(ptr(card), foot)
        gtk_revealer_set_child(op(widget), card)
        tailscode_set_accessible_label(card, ShippedWords.section)
    }

    var isShown: Bool { gtk_revealer_get_reveal_child(op(widget)) != 0 }

    func hide() {
        drawn = nil
        drawnRows = []
        gtk_revealer_set_reveal_child(op(widget), 0)
    }

    /// Draws a face. The card slides in the first time there are rows and away when there are
    /// none; between those only what changed is redrawn, and a model's pick arriving makes its
    /// row rise into first place rather than appear there.
    func show(_ face: ShippedLive.Face, namesServer: Bool) {
        guard face.shows, let board = face.board else { return hide() }
        guard face != drawn else { return }
        let before = drawn
        drawn = face
        let shown = Array(face.rows.prefix(Self.shownRows))
        gtk_label_set_text(
            op(title),
            ShippedWords.header(count: shown.count, total: shown.count, closest: board.closest).uppercased())
        drawNote(face)
        let ids = shown.map { $0.id + ($0.why ?? "") }
        if ids != drawnRows {
            let rose = face.isRanked && before?.isRanked != true && before?.query == face.query
            drawRows(shown, namesServer: namesServer, rose: rose)
            drawnRows = ids
        }
        drawFoot(face, more: board.total - shown.count)
        if face.isReading { Gtk.addClass(card, "reading") } else { Gtk.removeClass(card, "reading") }
        gtk_revealer_set_reveal_child(op(widget), 1)
    }

    private func drawNote(_ face: ShippedLive.Face) {
        let text = face.note
        gtk_label_set_text(op(note), text ?? "")
        gtk_widget_set_visible(note, text == nil ? 0 : 1)
        gtk_widget_set_visible(spark, text == nil ? 0 : 1)
        if face.isReading {
            Gtk.addClass(spark, "reading")
            Gtk.addClass(note, "reading")
        } else {
            Gtk.removeClass(spark, "reading")
            Gtk.removeClass(note, "reading")
        }
        Tip.set(note, text ?? "")
    }

    private func drawRows(_ shown: [ShippedSearch.Row], namesServer: Bool, rose: Bool) {
        Gtk.removeChildren(of: rows)
        for (place, row) in shown.enumerated() {
            let profileID = row.profileID
            let sessionID = row.sessionID
            let button = SidebarRow.shipped(row, namesServer: namesServer) { [weak self] in
                Gtk.onMain { [weak self] in self?.onOpen(profileID, sessionID) }
            }
            Gtk.margins(button, top: 0, bottom: 0, leading: 4, trailing: 4)
            if rose { Gtk.addClass(button, place == 0 ? "shipped-rise" : "shipped-sink") }
            gtk_box_append(ptr(rows), button)
        }
    }

    private func drawFoot(_ face: ShippedLive.Face, more: Int) {
        Gtk.removeChildren(of: foot)
        if let offer = face.offer {
            let row = SidebarRow.shippedOffer(
                offer, onAccept: { [weak self] in Gtk.onMain { [weak self] in self?.onAccept() } },
                onDecline: { [weak self] in Gtk.onMain { [weak self] in self?.onDecline() } })
            gtk_box_append(ptr(foot), row)
        } else if face.invites {
            gtk_box_append(
                ptr(foot),
                SidebarRow.shippedInvite(
                    onSetUp: { [weak self] in Gtk.onMain { [weak self] in self?.onSetUp() } },
                    onDecline: { [weak self] in Gtk.onMain { [weak self] in self?.onDeclineInvite() } }))
        }
        let button = Gtk.button(ShippedWords.more(more), css: ["flat", "shipped-more"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.onMore() }
        }
        if let child = gtk_button_get_child(ptr(button)), tailscode_is_label(child) != 0 {
            gtk_label_set_xalign(op(child), 0)
            gtk_label_set_ellipsize(op(child), PANGO_ELLIPSIZE_END)
        }
        Gtk.margins(button, top: 0, bottom: 4, leading: 4, trailing: 4)
        gtk_box_append(ptr(foot), button)
    }
}

extension SidebarRow {
    /// Nobody could read the rows: a model of the person's own would, and the press that sets one
    /// up is here, beside the rows it would have read.
    static func shippedInvite(
        onSetUp: @escaping @Sendable () -> Void, onDecline: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.addClass(column, "shipped-offer")
        Gtk.margins(column, top: 4, bottom: 6, leading: 8, trailing: 8)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_box_append(ptr(line), Gtk.label("\u{2726}", css: "shipped-spark", selectable: false))
        let words = Gtk.label(ShippedWords.invite, css: "row-title", wrap: true, selectable: false)
        gtk_label_set_xalign(op(words), 0)
        gtk_widget_set_hexpand(words, 1)
        gtk_box_append(ptr(line), words)
        Gtk.margins(line, top: 6, leading: 2)
        gtk_box_append(ptr(column), line)
        let buttons = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let setUp = Gtk.button(ShippedWords.inviteAction, css: ["suggested-action"], onClick: onSetUp)
        Tip.set(setUp, ShippedWords.inviteHint)
        gtk_box_append(ptr(buttons), setUp)
        gtk_box_append(
            ptr(buttons), Gtk.button(ShippedWords.offerDismiss, css: ["flat", "dim"], onClick: onDecline))
        gtk_box_append(ptr(column), buttons)
        return column
    }
}
