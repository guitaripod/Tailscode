import CAdw
import CGtkShim
import Foundation

/// The widget a video tile lays over its first frame: ``PlayMarkPaint`` on a drawing area, lit
/// while the pointer rests on the tile.
final class MediaPlayMark: @unchecked Sendable {
    let widget = gtk_drawing_area_new()!
    private var lit = false

    private final class Holder: @unchecked Sendable {
        weak var mark: MediaPlayMark?
        init(_ mark: MediaPlayMark) { self.mark = mark }
    }

    /// `side` is the box the mark is drawn in, the disc keeping its share of it.
    init(side: Double = PlayMarkPaint.box) {
        gtk_drawing_area_set_content_width(ptr(widget), Int32(side))
        gtk_drawing_area_set_content_height(ptr(widget), Int32(side))
        gtk_widget_set_can_target(widget, 0)
        gtk_widget_set_can_focus(widget, 0)
        tailscode_set_accessible_hidden(widget, 1)
        _ = Gtk.releaseInstalled
        let box = Unmanaged.passRetained(Holder(self)).toOpaque()
        gtk_drawing_area_set_draw_func(
            ptr(widget),
            { _, cr, width, height, raw in
                guard let cr, let raw,
                    let mark = Unmanaged<Holder>.fromOpaque(raw).takeUnretainedValue().mark
                else { return }
                let scale = min(1, Double(min(width, height)) / PlayMarkPaint.box)
                guard scale > 0 else { return }
                cairo_scale(cr, scale, scale)
                PlayMarkPaint.paint(
                    cr, width: Double(width) / scale, height: Double(height) / scale, lit: mark.lit)
            }, box,
            { raw in
                guard let raw else { return }
                Unmanaged<Holder>.fromOpaque(raw).release()
            })
    }

    /// The pointer came onto the tile the mark stands on, or left it.
    func setLit(_ lit: Bool) {
        guard lit != self.lit else { return }
        self.lit = lit
        gtk_widget_queue_draw(widget)
    }
}
