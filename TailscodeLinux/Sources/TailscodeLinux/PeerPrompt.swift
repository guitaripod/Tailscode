import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A person's message read apart from the tags peers put in it (``PeerMark``): the roster the
/// bridge wrote after the words never shows, each chip is drawn where its `@handle` stood, a chat's
/// by its title and as the way there, and a message another model wrote is a grey bubble rather than
/// the person's own rule: a peer's brief from its lead, or a question from another of the person's
/// chats, under a line that says which one asks and opens it.
struct PeerPrompt: Hashable {
    var words: String
    var spans: [PeerSpan]
    /// The message is a peer's brief from its lead.
    var task: Bool
    /// The chat that asks, when the message is a question from one of the person's others.
    var asker: PeerTaskHeader?
    var messageID: String

    /// The reading of a message that holds a peer tag, nil for one that holds none.
    static func read(_ text: String, messageID: String) -> PeerPrompt? {
        guard PeerMark.mayHold(text) else { return nil }
        let split = PeerMark.split(text)
        guard split.task != nil || !split.roster.isEmpty || split.carriedResults || split.words != text else { return nil }
        return PeerPrompt(words: split.words, spans: split.spans, task: split.task != nil,
            asker: split.task.flatMap { $0.isAsk ? $0 : nil }, messageID: messageID)
    }

    static func widget(_ peer: PeerPrompt, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let markup = Self.markup(peer)
        let label = Gtk.markupLabel(markup, css: "prompt-text")
        gtk_widget_set_hexpand(label, 1)
        let messageID = peer.messageID
        if peer.task {
            let bubble = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            Gtk.addClass(bubble, "peer-task-bubble")
            gtk_box_append(ptr(bubble), label)
            gtk_widget_set_halign(bubble, GTK_ALIGN_START)
            let bits = UInt(bitPattern: bubble)
            Gtk.onRightClickCapture(bubble) { x, y in context.presentMessageMenu?(messageID, bits, x, y) }
            guard let asker = peer.asker else { return bubble }
            let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
            gtk_box_append(ptr(column), askerLine(asker))
            gtk_box_append(ptr(column), bubble)
            return column
        }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let rule = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(rule, "prompt-rule")
        gtk_widget_set_size_request(rule, 2, -1)
        gtk_box_append(ptr(row), rule)
        gtk_box_append(ptr(row), label)
        let bits = UInt(bitPattern: row)
        Gtk.onRightClickCapture(row) { x, y in context.presentMessageMenu?(messageID, bits, x, y) }
        return row
    }

    /// Who asks, and the way to the chat they ask from.
    private static func askerLine(_ asker: PeerTaskHeader) -> UnsafeMutablePointer<GtkWidget> {
        let words = PeerReading.asks(asker)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(line), PeerFace.widget(model: asker.lead, name: asker.leadName, side: 16))
        gtk_box_append(ptr(line), Gtk.label(words + " ›", css: "peer-asker-words", selectable: false))
        let door = gtk_button_new()!
        Gtk.addClass(door, "flat")
        Gtk.addClass(door, "peer-asker")
        gtk_widget_set_halign(door, GTK_ALIGN_START)
        gtk_button_set_child(ptr(door), line)
        tailscode_set_accessible_label(door, words)
        let session = asker.session ?? ""
        gtk_widget_set_sensitive(door, session.isEmpty ? 0 : 1)
        Gtk.connect(UnsafeMutableRawPointer(door), "clicked") {
            Gtk.onMain { mainWindow?.openSession(withID: session) }
        }
        return door
    }

    /// The words as markup with each chip set strong in the accent, everything else exactly as a
    /// plain prompt draws it.
    static func markup(_ peer: PeerPrompt) -> String {
        _ = LabelLinks.installed
        let palette = MatrixTheme.palette
        let characters = Array(peer.words)
        var out = ""
        var cursor = 0
        for span in peer.spans.sorted(by: { $0.start < $1.start }) where span.start >= cursor && span.start + span.length <= characters.count {
            out += PangoMarkdown.plainWithLinks(String(characters[cursor..<span.start]), accent: palette.accent)
            let ink = "<span weight=\"bold\" foreground=\"\(palette.info)\" underline=\"none\">"
            if let chat = span.chat {
                let address = PangoMarkdown.escape(chat.link)
                let title = PangoMarkdown.escape(chat.title)
                out += "<a href=\"\(address)\" title=\"\(title)\">\(ink)\(PangoMarkdown.escape(span.shown))</span></a>"
            } else {
                out += ink + PangoMarkdown.escape(String(characters[span.start..<(span.start + span.length)])) + "</span>"
            }
            cursor = span.start + span.length
        }
        out += PangoMarkdown.plainWithLinks(String(characters[cursor...]), accent: palette.accent)
        return out
    }
}
