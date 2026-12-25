import CAdw
import CCastArt
import CGtkShim
import Foundation
import TailscodeCore

/// Lays sculpted characters onto a Cairo canvas, for the faces in lists and chats and for icons.
enum SculptPaint {
    /// The icons whose finest page had not been read when they were drawn, by their widget's address.
    nonisolated(unsafe) private static var waiting: Set<UInt> = []

    /// Hands Core the way to the characters this program carries, before the first face or icon is drawn, and has
    /// whatever holds still drawn again when a finer page has come.
    static func install() {
        CastArt.register { name in
            var length = 0
            return tailscode_cast_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
        }
        NotificationCenter.default.addObserver(forName: SculptStudio.didRead, object: nil, queue: nil) { _ in
            Gtk.onMain {
                AgentsCanvas.repaintAll()
                for address in waiting { UnsafeMutablePointer<GtkWidget>(bitPattern: address).map { gtk_widget_queue_draw($0) } }
                waiting = []
            }
        }
    }

    /// Keeps an icon until its character can be drawn finer; one that goes away meanwhile is forgotten.
    static func await(_ mark: BrandMark, side: Double, for widget: UnsafeMutablePointer<GtkWidget>) {
        guard !SculptStudio.shared.isFine(mark, side: side) else { return }
        waiting.insert(UInt(bitPattern: widget))
    }

    static func forget(_ widget: UInt) { waiting.remove(widget) }

    /// Lays `pose` with its 24-unit box's corner at `place` and `unit` points to a unit, on a canvas whose points
    /// are `scale` pixels, and answers whether it did: a character too small to be seen as a sculpture, or never
    /// sculpted, is left to its flat shapes.
    static func lay(
        _ pose: SculptPose, in cr: OpaquePointer, at place: (x: Double, y: Double, unit: Double), scale: Double, room: Double = 12,
        flash: FaceFlash? = nil, alpha: Double = 1
    ) -> Bool {
        guard
            var picture = SculptStudio.shared.picture(
                pose, unit: place.unit * scale, x: place.x * scale, y: place.y * scale, room: room, flash: flash)
        else { return false }
        let width = Int32(picture.width), height = Int32(picture.height)
        picture.pixels.withUnsafeMutableBytes { raw in
            guard
                let surface = cairo_image_surface_create_for_data(
                    raw.bindMemory(to: UInt8.self).baseAddress, CAIRO_FORMAT_ARGB32, width, height, width * 4)
            else { return }
            cairo_save(cr)
            cairo_scale(cr, 1 / scale, 1 / scale)
            cairo_set_source_surface(cr, surface, Double(picture.x), Double(picture.y))
            cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_BILINEAR)
            cairo_paint_with_alpha(cr, alpha)
            cairo_restore(cr)
            cairo_surface_finish(surface)
            cairo_surface_destroy(surface)
        }
        return true
    }
}
