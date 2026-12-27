import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A video an agent named, playing where its row stands: the first frame is the tile's face until
/// a press gives it a player, and under the picture a transport the press never rebuilds — play and
/// pause, where it is, a bar to seek on, sound and full size. The player is the deck's (`MediaDeck`),
/// so a row rebuilt by a streamed token hands the same render area back into its new stage rather
/// than starting the clip again; a clip of a few seconds loops, a longer one opens where it was left,
/// and the full-size control hands the place it reached to the sheet.
enum InlineVideoTile {
    /// The transport's widgets, handed to the deck as bits: GTK destroys them with their row.
    private struct Transport {
        let box: UnsafeMutablePointer<GtkWidget>
        let button: UnsafeMutablePointer<GtkWidget>
        let position: UnsafeMutablePointer<GtkWidget>
        let bar: UnsafeMutablePointer<GtkWidget>
        let mute: UnsafeMutablePointer<GtkWidget>
    }

    static func make(
        _ ready: MediaDeck.Ready, name: String, reference: FileReference, key: String,
        context: TranscriptContext
    ) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        let stage = gtk_overlay_new()!
        Gtk.addClass(stage, "image-part")
        Gtk.addClass(stage, "media-frame")
        gtk_widget_set_halign(stage, GTK_ALIGN_START)
        let width = ImagePreview.deskWidth
        let height = width * 9 / 16
        gtk_widget_set_size_request(stage, Int32(width), Int32(height))

        if let picture = poster(ready, key: key, context: context, width: Int32(width), height: Int32(height)) {
            gtk_overlay_set_child(op(stage), picture)
        }
        let mark = MediaPlayMark()
        gtk_widget_set_halign(mark.widget, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(mark.widget, GTK_ALIGN_CENTER)
        gtk_overlay_add_overlay(op(stage), mark.widget)
        var chip: UnsafeMutablePointer<GtkWidget>?
        if let length = MediaTileReading.progress(at: nil, of: ready.duration) {
            let label = Gtk.label(length, css: "media-length", selectable: false)
            gtk_widget_set_halign(label, GTK_ALIGN_END)
            gtk_widget_set_valign(label, GTK_ALIGN_END)
            Gtk.margins(label, 6)
            gtk_widget_set_can_target(label, 0)
            gtk_overlay_add_overlay(op(stage), label)
            chip = label
        }

        let opener = gtk_button_new()!
        Gtk.addClass(opener, "flat")
        Gtk.addClass(opener, "media-opener")
        gtk_widget_set_halign(opener, GTK_ALIGN_START)
        gtk_button_set_child(ptr(opener), stage)
        Tip.set(opener, Localized.text("Play %@", name))
        tailscode_set_accessible_label(opener, Localized.text("Play %@", name))
        let play = context.playMedia
        Gtk.connect(UnsafeMutableRawPointer(opener), "clicked") { play?(reference, key) }
        let menu = context.presentClipMenu
        let bits = UInt(bitPattern: opener)
        Gtk.onRightClickCapture(opener) { x, y in menu?(reference, key, bits, x, y) }
        watchPointer(on: opener, mark: mark)

        let transport = transport(
            name: name, reference: reference, key: key, duration: ready.duration, context: context)
        gtk_widget_set_visible(transport.box, 0)
        gtk_box_append(ptr(column), opener)
        gtk_box_append(ptr(column), transport.box)
        gtk_box_append(
            ptr(column),
            Gtk.label(
                MediaTileReading.caption(name: name, kind: .video, duration: ready.duration),
                css: "row-detail", selectable: false))

        MediaDeck.shared.attachInline(
            key, stage: stage,
            transport: MediaDeck.LiveTransport(
                transport: transport.box,
                opener: opener,
                mark: mark.widget,
                chip: chip,
                button: transport.button,
                position: transport.position,
                bar: transport.bar,
                mute: transport.mute))
        return column
    }

    /// The first frame fitted into the 16:9 frame, or a blank of the same size while the poster is
    /// on its way back into the picture store.
    private static func poster(
        _ ready: MediaDeck.Ready, key: String, context: TranscriptContext, width: Int32, height: Int32
    ) -> UnsafeMutablePointer<GtkWidget>? {
        let posterBits = context.texture(forKey: MediaDeck.posterKey(key))
        if posterBits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: posterBits)) {
            let textureWidth = tailscode_texture_width(texture)
            let textureHeight = tailscode_texture_height(texture)
            let scale = min(
                Double(width) / Double(max(1, textureWidth)),
                Double(ImagePreview.deskHeight) / Double(max(1, textureHeight)), 1)
            let fitted = (Int32(Double(textureWidth) * scale), Int32(Double(textureHeight) * scale))
            guard let picture = tailscode_picture_for_texture_sized(texture, fitted.0, fitted.1) else {
                return nil
            }
            gtk_picture_set_content_fit(op(picture), GTK_CONTENT_FIT_CONTAIN)
            gtk_widget_set_size_request(picture, fitted.0, fitted.1)
            return picture
        }
        let blank = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_size_request(blank, width, height)
        if let poster = ready.poster { MediaDeck.shared.restorePoster(key, from: poster) }
        return blank
    }

    private static func transport(
        name: String, reference: FileReference, key: String, duration: Double?,
        context: TranscriptContext
    ) -> Transport {
        let box = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(box, "clip-transport")
        gtk_widget_set_size_request(box, Int32(ImagePreview.deskWidth), -1)
        let button = Gtk.button("▶", css: ["flat", "clip-button"], onClick: {})
        let position = Gtk.label(
            MediaTileReading.progress(at: 0, of: duration) ?? "", css: "clip-time", selectable: false)
        gtk_widget_set_size_request(position, 78, -1)
        let bar = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 1, 0.0005)!
        gtk_scale_set_draw_value(ptr(bar), 0)
        gtk_widget_set_hexpand(bar, 1)
        gtk_widget_set_valign(bar, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(bar, 60, -1)
        tailscode_set_accessible_label(bar, Localized.text("Position in %@", name))
        let mute = Gtk.button("🔊", css: ["flat", "clip-button"], onClick: {})
        let full = Gtk.button("⤢", css: ["flat", "clip-button"], onClick: {})
        let deck = MediaDeck.shared
        let controls: [(UnsafeMutablePointer<GtkWidget>, String)] = [
            (button, Localized.text("Play or pause %@", name)),
            (mute, Localized.text("Sound in %@", name)),
            (full, Localized.text("Open %@ full size", name)),
        ]
        for (widget, label) in controls {
            Tip.set(widget, label)
            tailscode_set_accessible_label(widget, label)
            gtk_widget_set_focus_on_click(widget, 0)
            gtk_widget_set_valign(widget, GTK_ALIGN_CENTER)
        }
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [deck] in
            Gtk.onMain { deck.toggleInline() }
        }
        Gtk.connect(UnsafeMutableRawPointer(mute), "clicked") { [deck] in
            Gtk.onMain { deck.muteInline() }
        }
        let open = context.openMedia
        Gtk.connect(UnsafeMutableRawPointer(full), "clicked") { open?(reference, key) }
        let barBits = UInt(bitPattern: bar)
        Gtk.connect(UnsafeMutableRawPointer(bar), "value-changed") { [deck] in
            guard !deck.isSettingInlineBar,
                let range = UnsafeMutablePointer<GtkWidget>(bitPattern: barBits)
            else { return }
            let value = gtk_range_get_value(ptr(range))
            Gtk.onMain { deck.seekInline(to: value) }
        }
        for widget in [button, position, bar, mute, full] {
            gtk_box_append(ptr(box), widget)
        }
        return Transport(box: box, button: button, position: position, bar: bar, mute: mute)
    }

    /// Lifts a tile's play mark while the pointer rests on the tile. The controller's
    /// `contains-pointer` is read rather than its enter and leave signals, which a crossing
    /// between a widget and something inside it answers with a leave straight after the enter.
    private static func watchPointer(
        on opener: UnsafeMutablePointer<GtkWidget>, mark: MediaPlayMark
    ) {
        let motion = gtk_event_controller_motion_new()!
        gtk_widget_add_controller(opener, motion)
        let address = Int(bitPattern: UnsafeMutableRawPointer(motion))
        Gtk.onNotify(UnsafeMutableRawPointer(motion), property: "contains-pointer") {
            guard let raw = UnsafeMutableRawPointer(bitPattern: address) else { return }
            let inside = gtk_event_controller_motion_contains_pointer(op(raw)) != 0
            Gtk.onMain { mark.setLit(inside) }
        }
    }
}
