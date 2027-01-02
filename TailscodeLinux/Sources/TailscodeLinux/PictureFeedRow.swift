import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The line under a turn's pictures that opens everything the agent worked through: the newest few
/// as a small stack, the words, and how many there are.
enum PictureFeedRow {
    static let thumb: Int32 = 22
    /// How far each picture of the stack stands out from under the one before it.
    static let step: Int32 = 13

    static func make(_ line: PictureFeedLine, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_valign(row, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), stack(line.newest, context: context))
        gtk_box_append(ptr(row), Gtk.word(line.title, css: "feed-line-title"))
        gtk_box_append(ptr(row), Gtk.word(line.countWords, css: "feed-line-count"))
        gtk_box_append(ptr(row), Gtk.word("›", css: "feed-line-count"))
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "feed-line")
        gtk_widget_set_halign(button, GTK_ALIGN_START)
        gtk_button_set_child(ptr(button), row)
        tailscode_set_accessible_label(button, line.spoken)
        let open = context.openFeed
        let turn = line.turn
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { open?(turn) }
        return button
    }

    /// The newest pictures as small overlapping tiles, drawn by one widget that asks for the ones it
    /// does not have and draws again when they land.
    private static func stack(_ files: [FileReference], context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let layer = PaintLayer()
        let count = Int32(files.count)
        gtk_widget_set_size_request(layer.widget, thumb + max(0, count - 1) * step, thumb)
        gtk_widget_set_valign(layer.widget, GTK_ALIGN_CENTER)
        gtk_widget_set_can_target(layer.widget, 0)
        tailscode_set_accessible_hidden(layer.widget, 1)
        layer.draw = { snapshot, _, _ in
            for (index, file) in files.enumerated() {
                let place = PictureFlight.Rect(
                    x: Double(Int32(index) * step), y: 0, width: Double(thumb), height: Double(thumb))
                PictureSmall.draw(file, in: place, radius: 5, ring: index > 0, on: snapshot)
            }
        }
        PictureSmall.follow(layer, files: files)
        for file in files where PictureSmall.texture(file) == 0 {
            context.requestImage?(PictureSmall.copy(of: file), PictureSmall.key(file))
        }
        return layer.widget
    }
}

/// Small copies of pictures, cut down by the server to a tile's size, for the feed, its line and the
/// viewer's filmstrip. They are kept in the one picture store beside the transcript's own previews.
enum PictureSmall {
    static let fit = 400

    static func key(_ file: FileReference) -> String { "small:" + (file.url ?? file.path ?? "") }

    /// The longest side of the copy a picture is drawn from where it leads a scene of the feed's story.
    static let leadFit = 1_200
    private static let leadMark = "lead:"

    static func leadKey(_ file: FileReference) -> String { leadMark + (file.url ?? file.path ?? "") }

    static func leadCopy(of file: FileReference) -> FileReference { ServerFile.preview(of: file, fit: leadFit) ?? file }

    /// The longest side the picture filed under `key` is decoded to.
    static func detail(of key: String) -> Int32 {
        key.hasPrefix(leadMark) ? Int32(leadFit) : TranscriptContext.bubbleMaxDimension
    }

    /// Whether the server said it has neither the picture nor a copy of it.
    static func isGone(_ file: FileReference) -> Bool {
        PictureStore.shared.isGone(key(file)) || PictureStore.shared.isGone(leadKey(file))
    }

    /// The reference the small copy is asked for by, which a server that cuts none answers whole.
    static func copy(of file: FileReference) -> FileReference { ServerFile.preview(of: file, fit: fit) ?? file }

    /// The small copy, or the preview the transcript holds of the same picture.
    static func texture(_ file: FileReference, rows: [String] = []) -> UInt {
        let own = PictureStore.shared.texture(forKey: key(file))
        guard own == 0 else { return own }
        for row in rows {
            let held = PictureStore.shared.texture(forKey: row)
            if held != 0 { return held }
        }
        return 0
    }

    static func ask(_ file: FileReference, backend: (any CodingAgentBackend)?) {
        let key = key(file)
        guard !PictureStore.shared.has(key) else { return }
        PictureLoader.request(copy(of: file), key: key, backend: backend)
    }

    static func draw(
        _ file: FileReference, in place: PictureFlight.Rect, radius: Double, ring: Bool, on snapshot: PaintSnapshot
    ) {
        let bits = texture(file)
        if ring {
            let page = PresenceRGB(hex: MatrixTheme.palette.canvas) ?? PresenceRGB(red: 0, green: 0, blue: 0)
            fill(place, by: 1.5, radius: radius + 1.5, page, 1, on: snapshot)
        }
        let ink = PresenceRGB(hex: MatrixTheme.palette.textDim) ?? PresenceRGB(red: 0.5, green: 0.5, blue: 0.5)
        fill(place, by: 0, radius: radius, ink, 0.22, on: snapshot)
        guard bits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)) else { return }
        let aspect = Double(tailscode_texture_width(texture)) / Double(max(1, tailscode_texture_height(texture)))
        let whole = PictureFlight.fill(aspect: aspect, frame: place)
        tailscode_snap_push_rounded_clip(snapshot.raw, place.x, place.y, place.width, place.height, radius)
        tailscode_snap_texture(snapshot.raw, texture, whole.x, whole.y, whole.width, whole.height)
        gtk_snapshot_pop(snapshot.raw)
    }

    private static func fill(
        _ place: PictureFlight.Rect, by grown: Double, radius: Double, _ color: PresenceRGB, _ alpha: Double,
        on snapshot: PaintSnapshot
    ) {
        let x = place.x - grown, y = place.y - grown
        let width = place.width + 2 * grown, height = place.height + 2 * grown
        var ink = GdkRGBA(
            red: Float(color.red), green: Float(color.green), blue: Float(color.blue), alpha: Float(alpha))
        var all = graphene_rect_t(
            origin: graphene_point_t(x: Float(x), y: Float(y)),
            size: graphene_size_t(width: Float(width), height: Float(height)))
        tailscode_snap_push_rounded_clip(snapshot.raw, x, y, width, height, radius)
        gtk_snapshot_append_color(snapshot.raw, &ink, &all)
        gtk_snapshot_pop(snapshot.raw)
    }

    /// Draws `layer` again whenever one of `files` lands, for as long as its widget lives.
    static func follow(_ layer: PaintLayer, files: [FileReference]) {
        let keys = Set(files.map(key))
        let token = PictureStore.shared.addObserver { [weak layer] landed, _ in
            guard keys.contains(landed) else { return }
            Gtk.onMain { [weak layer] in layer?.redraw() }
        }
        Gtk.whenGone(layer.widget) { PictureStore.shared.removeObserver(token) }
    }
}
