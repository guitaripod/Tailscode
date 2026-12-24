import CAdw
import CGtkShim
import TailscodeCore

/// Who stands for a model that was mentioned or is running beside the chat: its maker's creature,
/// or a dot in the model's colour for a maker nobody here can place.
enum PeerFace {
    static func widget(_ chip: PeerChip, side: Int32) -> UnsafeMutablePointer<GtkWidget> {
        widget(model: chip.model, name: chip.name, side: side)
    }

    static func widget(model: String, name: String, side: Int32) -> UnsafeMutablePointer<GtkWidget> {
        if let mark = BrandMark.maker(id: model, name: name) {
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
