import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The line over a model's words in a conversation more than one model speaks in (docs/guests.md):
/// its living face with a small mark of what it is doing in the corner, its name, and, when it
/// answers another model, that model's face at the other end of a thread the light runs along while
/// it speaks. A press on a guest's line puts the next words to it. The row keeps its widget while
/// what the model does changes, so the face goes from one act into the next.
final class ChatVoiceRow: @unchecked Sendable {
    private static let key = "chat-voice-row"
    private static let tones = ["voice-live", "voice-attention", "voice-danger", "voice-quiet"]

    let widget: UnsafeMutablePointer<GtkWidget>
    private let face = AgentsFace.held(size: .row)
    private let mark = Gtk.word("", css: "voice-mark")
    private let link = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private let label = Gtk.markupLabel("", css: "voice-name", wrap: false)
    private var shown: ChatVoice?

    static func make(_ voice: ChatVoice, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let row = ChatVoiceRow(voice, context: context)
        g_object_set_data_full(
            ptr(row.widget), key, Unmanaged.passRetained(row).toOpaque(),
            { raw in
                guard let raw else { return }
                Unmanaged<ChatVoiceRow>.fromOpaque(raw).release()
            })
        return row.widget
    }

    /// The row a widget is, for the pane that restates one in place.
    static func current(of widget: UnsafeMutablePointer<GtkWidget>) -> ChatVoiceRow? {
        guard let raw = g_object_get_data(ptr(widget), key) else { return nil }
        return Unmanaged<ChatVoiceRow>.fromOpaque(raw).takeUnretainedValue()
    }

    private init(_ voice: ChatVoice, context: TranscriptContext) {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 9)
        let seat = gtk_overlay_new()!
        gtk_overlay_set_child(op(seat), face.widget)
        gtk_widget_set_halign(mark, GTK_ALIGN_END)
        gtk_widget_set_valign(mark, GTK_ALIGN_END)
        gtk_widget_set_can_target(mark, 0)
        gtk_overlay_add_overlay(op(seat), mark)
        gtk_widget_set_valign(seat, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(link, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(label, GTK_ALIGN_CENTER)
        gtk_label_set_selectable(op(label), 0)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        for child in [seat, link, label] { gtk_box_append(ptr(line), child) }
        gtk_widget_set_halign(line, GTK_ALIGN_START)
        if let guest = voice.party.guest {
            let speak = context.speakTo
            widget = gtk_button_new()!
            Gtk.addClass(widget, "voice-row")
            Gtk.addClass(widget, "flat")
            gtk_button_set_child(ptr(widget), line)
            gtk_widget_set_halign(widget, GTK_ALIGN_START)
            Gtk.connect(widget, "clicked") { speak?(guest) }
            if let words = voice.pressWords { Tip.set(widget, words) }
        } else {
            widget = line
            Gtk.addClass(widget, "voice-row")
        }
        restate(voice, context: context)
    }

    /// What the line says, for a harness: its words, its mark and whether a light runs.
    private(set) var reading = ""

    func restate(_ voice: ChatVoice, context: TranscriptContext) {
        let before = shown
        shown = voice
        face.show(
            voice.party.crest(own: context.agentType), icon: voice.act.pose, settled: false,
            seed: context.peerHome + (voice.party.guest?.handle ?? ""), finishedAt: nil)
        let icon = voice.act.icon
        gtk_label_set_text(op(mark), icon.glyph)
        for tone in Self.tones { gtk_widget_remove_css_class(mark, tone) }
        Gtk.addClass(mark, "voice-" + icon.tone.rawValue)
        if voice.act.isLive { Gtk.addClass(mark, "voice-moves") } else { gtk_widget_remove_css_class(mark, "voice-moves") }
        if before == nil || before?.answers != voice.answers || before?.act.isLive != voice.act.isLive {
            Gtk.removeChildren(of: link)
            if let answers = voice.answers {
                let thread = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
                Gtk.addClass(thread, "chat-thread")
                if voice.act.isLive { Gtk.addClass(thread, "chat-thread-live") }
                gtk_widget_set_valign(thread, GTK_ALIGN_CENTER)
                gtk_box_append(ptr(link), thread)
                gtk_box_append(ptr(link), PeerFace.chat(
                    model: answers.model, name: answers.name, known: answers.look(own: context.agentType), side: 20, working: false))
            }
            gtk_widget_set_visible(link, voice.answers == nil ? 0 : 1)
        }
        let rest = [voice.toWords, voice.detail(chatServer: context.peerHome)].compactMap { $0 }.joined(separator: " · ")
        let quiet = rest.isEmpty ? "" : "  <span alpha=\"65%\" weight=\"normal\">\(PangoMarkdown.escape(rest))</span>"
        gtk_label_set_markup(op(label), "<b>\(PangoMarkdown.escape(voice.name))</b>" + quiet)
        reading = "\(voice.name)|\(rest)|\(voice.act)|\(voice.answers != nil && voice.act.isLive)"
        tailscode_set_accessible_label(widget, voice.spoken)
    }
}
