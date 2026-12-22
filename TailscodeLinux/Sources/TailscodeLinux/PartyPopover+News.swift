import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The strip at the head of the party that says what the catalogs said lately (`ModelNews`): a
/// newer model on a line the person uses, or one they hold that a server stopped offering. Each
/// line is the model on its house's colour, one sentence, its presses and a close. A hold offers
/// those presses and dismisses the line, or every line when more than one is showing. It is built
/// with the popover and only ever shrinks while open, because a popover pops down when what it
/// holds asks for more room than it was presented with.
extension PartyPopover {
    func newsStrip() -> UnsafeMutablePointer<GtkWidget> {
        let strip = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        Gtk.addClass(strip, "party-news")
        Gtk.margins(strip, top: 8, leading: 12, trailing: 12)
        newsBox = strip
        return strip
    }

    func fillNews(_ inputs: PartyInputs) {
        let lines = inputs.news()
        guard let newsBox, !alreadySays(news: lines) else { return }
        Gtk.removeChildren(of: newsBox)
        gtk_widget_set_visible(newsBox, lines.isEmpty ? 0 : 1)
        guard !lines.isEmpty else { return }
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.margins(head, bottom: 2, leading: 4)
        let spark = Gtk.word("✦", css: "party-news-spark")
        gtk_widget_set_valign(spark, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(head), spark)
        let title = Gtk.word(ModelNewsLine.heading(lines.count).uppercased(), css: "party-section")
        gtk_label_set_xalign(op(title), 0)
        gtk_widget_set_hexpand(title, 1)
        gtk_widget_set_valign(title, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(head), title)
        gtk_box_append(ptr(newsBox), head)
        for line in lines { gtk_box_append(ptr(newsBox), newsRow(line, among: lines.count)) }
    }

    private func newsRow(_ line: ModelNewsLine, among: Int) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(row, "party-news-row")
        if line.kind == .gone { Gtk.addClass(row, "party-news-gone") }
        tailscode_set_accessible_label(row, line.spoken)
        let dot = Gtk.word(line.kind == .gone ? "○" : "●", css: "dial-row-dot")
        gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
        if let chip = line.chip {
            Gtk.addClass(dot, ModelTint.identityClass(family: chip.family, name: chip.name))
        }
        gtk_box_append(ptr(row), dot)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(words, 1)
        gtk_widget_set_valign(words, GTK_ALIGN_CENTER)
        let name = Gtk.label(line.title, css: "party-news-title", wrap: true, selectable: false)
        gtk_label_set_xalign(op(name), 0)
        gtk_label_set_max_width_chars(op(name), 28)
        gtk_box_append(ptr(words), name)
        let detail = Gtk.label(line.detail, css: "party-news-detail", wrap: true, selectable: false)
        gtk_label_set_xalign(op(detail), 0)
        gtk_label_set_max_width_chars(op(detail), 40)
        gtk_box_append(ptr(words), detail)
        gtk_box_append(ptr(row), words)
        if let secondary = line.secondary {
            gtk_box_append(ptr(row), newsButton(secondary.title, css: "party-news-quiet", line: line, action: secondary.action))
        }
        if let primary = line.primary {
            gtk_box_append(ptr(row), newsButton(primary.title, css: "party-news-go", line: line, action: primary.action))
        }
        let close = gtk_button_new_from_icon_name("window-close-symbolic")!
        Gtk.addClass(close, "flat")
        Gtk.addClass(close, "party-news-close")
        gtk_widget_set_valign(close, GTK_ALIGN_CENTER)
        Tip.set(close, Localized.text("Dismiss"))
        tailscode_set_accessible_label(close, Localized.text("Dismiss"))
        let id = line.id
        Gtk.connect(UnsafeMutableRawPointer(close), "clicked") {
            Gtk.onMain { ModelNews.dismiss(id) }
        }
        gtk_box_append(ptr(row), close)
        let bits = UInt(bitPattern: row)
        let count = among
        Gtk.onRightClickCapture(row) { [weak self] x, y in
            Gtk.onMain { [weak self] in
                guard let self, let source = UnsafeMutablePointer<GtkWidget>(bitPattern: bits) else { return }
                self.presentNewsMenu(line, among: count, on: source, x: x, y: y)
            }
        }
        return row
    }

    private func newsButton(
        _ title: String, css: String, line: ModelNewsLine, action: ModelNewsLine.Action
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, css)
        gtk_button_set_child(ptr(button), Gtk.word(title, css: css + "-word"))
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        let id = line.id
        let name = line.title
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressNews(action, id: id, title: name) }
        }
        return button
    }

    private func presentNewsMenu(
        _ line: ModelNewsLine, among: Int, on widget: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double
    ) {
        var buckets: [Int: [(title: String, detail: String?, action: @Sendable () -> Void)]] = [:]
        for hold in line.hold(among: among) {
            let verb = hold.verb
            let id = line.id
            let name = line.title
            buckets[hold.section, default: []].append((
                title: hold.title, detail: nil,
                action: { [weak self] in
                    Gtk.onMain { [weak self] in self?.performHold(verb, id: id, title: name) }
                }
            ))
        }
        let sections = buckets.keys.sorted().compactMap { buckets[$0] }
        guard !sections.isEmpty else { return }
        Gtk.contextMenu(on: widget, x: x, y: y, sections: sections)
    }

    private func performHold(_ verb: ModelNewsLine.Hold.Verb, id: String, title: String) {
        switch verb {
        case .act(let action): pressNews(action, id: id, title: title)
        case .dismiss: ModelNews.dismiss(id)
        case .dismissAll: ModelNews.dismissAll()
        }
    }

    /// What a press on a line does. A swap and a refill are dealt with once pressed, so the line
    /// goes; a take leaves it to the model being used, which retires it, so a move to another
    /// server that is cancelled keeps the news.
    func pressNews(_ action: ModelNewsLine.Action, id: String, title: String) {
        switch action {
        case .take(let pick):
            close()
            hooks.pick(pick)
        case .swap(let slot, _, _):
            action.applyToParty()
            ModelNews.dismiss(id)
            announce(Localized.text("%@ is in slot %lld", title, slot + 1))
        case .place(let preset, let home):
            ModelNews.dismiss(id)
            add(preset, home: home, title: title)
        case .refill(let slot):
            ModelNews.dismiss(id)
            beginFill(slot)
        }
    }
}
