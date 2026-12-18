import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A person's message read apart from the tags peers put in it (``PeerMark``): the roster the
/// bridge wrote after the words never shows, each chip is drawn where its `@handle` stood, and a
/// peer's first message, which its lead wrote, is a grey bubble rather than the person's own rule.
struct PeerPrompt: Hashable {
    var words: String
    var spans: [PeerSpan]
    /// The message is a peer's brief from its lead.
    var task: Bool
    var messageID: String

    /// The reading of a message that holds a peer tag, nil for one that holds none.
    static func read(_ text: String, messageID: String) -> PeerPrompt? {
        guard PeerMark.mayHold(text) else { return nil }
        let split = PeerMark.split(text)
        guard split.task != nil || !split.roster.isEmpty || split.carriedResults || split.words != text else { return nil }
        return PeerPrompt(words: split.words, spans: split.spans, task: split.task != nil, messageID: messageID)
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
            return bubble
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

    /// The words as markup with each chip set strong in the accent, everything else exactly as a
    /// plain prompt draws it.
    static func markup(_ peer: PeerPrompt) -> String {
        let palette = MatrixTheme.palette
        let characters = Array(peer.words)
        var out = ""
        var cursor = 0
        for span in peer.spans.sorted(by: { $0.start < $1.start }) where span.start >= cursor && span.start + span.length <= characters.count {
            out += PangoMarkdown.plainWithLinks(String(characters[cursor..<span.start]), accent: palette.accent)
            let chip = String(characters[span.start..<(span.start + span.length)])
            out += "<span weight=\"bold\" foreground=\"\(palette.info)\">\(PangoMarkdown.escape(chip))</span>"
            cursor = span.start + span.length
        }
        out += PangoMarkdown.plainWithLinks(String(characters[cursor...]), accent: palette.accent)
        return out
    }
}
