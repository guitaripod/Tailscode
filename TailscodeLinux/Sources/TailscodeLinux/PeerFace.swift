import CAdw
import CGtkShim
import TailscodeCore

/// Who stands for a model that was mentioned or is running beside the chat: its maker's creature,
/// or a dot in the model's colour for a maker nobody here can place.
enum PeerFace {
    static func widget(_ chip: PeerChip, side: Int32) -> UnsafeMutablePointer<GtkWidget> {
        widget(model: chip.model, name: chip.faceName, side: side)
    }

    /// A chat's face: its model's, with a ring round it while the chat is at work. The ring's room is
    /// always there, so a chat that starts or stops working moves nothing beside it.
    static func chat(model: String, name: String, known: MarkLook? = nil, side: Int32, working: Bool) -> UnsafeMutablePointer<GtkWidget> {
        let seat = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(seat, "chat-face")
        if working { Gtk.addClass(seat, "chat-face-working") }
        gtk_widget_set_valign(seat, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(seat), widget(model: model, name: name, known: known, side: side))
        return seat
    }

    static func widget(model: String, name: String, known: MarkLook? = nil, side: Int32) -> UnsafeMutablePointer<GtkWidget> {
        if let mark = known ?? MarkLook.maker(id: model, name: name) {
            let face = BrandMarkView.widget(mark, side: side)
            gtk_widget_set_halign(face, GTK_ALIGN_CENTER)
            return face
        }
        let dot = Gtk.word("●", css: "peer-face-dot")
        gtk_widget_set_size_request(dot, side, side)
        gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(dot, GTK_ALIGN_CENTER)
        Gtk.addClass(dot, ModelTint.identityClass(family: ModelTint.family(model), name: name))
        return dot
    }
}
