import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The rows of a step list as pictures. A list is drawn again on every frame of a scroll, and a
/// canvas's drawing is only recorded when it is asked for: the renderer plays the recording back
/// into pixels each time, so a row's edge, its bracket, its glyph and its words were stroked,
/// filled and set anew for every frame the row stayed in view. A row is painted once for what it
/// shows, at the display's own scale, and a frame of a scroll copies it to where it stands.
final class BrainRowPictures {
    /// Everything a row's picture is drawn from.
    struct Stamp: Equatable {
        let row: NeuralStepList.Row
        let joinsAbove: Bool
        let joinsBelow: Bool
        let isCursor: Bool
        let isHovered: Bool
        let pointerHere: Bool
        let copied: Bool
        let copyHot: Bool
        let query: String
        let width: Double
        let height: Double
    }

    /// How many pictures are kept when more rows than this have been drawn since the last trim.
    static let most = 32

    private var held: [String: (stamp: Stamp, picture: OpaquePointer)] = [:]
    private var used = Set<String>()
    private var scale = 0.0
    private var look = ""

    deinit { removeAll() }

    /// Starts a paint at the display's scale and in the theme's look: pictures made for another
    /// scale or another look are let go.
    func begin(scale next: Double, look nextLook: String) {
        if next != scale || nextLook != look {
            removeAll()
            scale = next
            look = nextLook
        }
        used.removeAll(keepingCapacity: true)
    }

    /// The row's picture, painted now when the row shows something it did not.
    func picture(_ stamp: Stamp, paint: (OpaquePointer) -> Void) -> OpaquePointer? {
        used.insert(stamp.row.id)
        if let kept = held[stamp.row.id] {
            if kept.stamp == stamp { return kept.picture }
            cairo_surface_destroy(kept.picture)
            held[stamp.row.id] = nil
        }
        guard scale > 0,
            let made = cairo_image_surface_create(
                CAIRO_FORMAT_ARGB32, Int32((stamp.width * scale).rounded(.up)),
                Int32((stamp.height * scale).rounded(.up))),
            cairo_surface_status(made) == CAIRO_STATUS_SUCCESS
        else { return nil }
        cairo_surface_set_device_scale(made, scale, scale)
        guard let cr = cairo_create(made) else {
            cairo_surface_destroy(made)
            return nil
        }
        paint(cr)
        cairo_destroy(cr)
        held[stamp.row.id] = (stamp, made)
        return made
    }

    /// Ends a paint: when more pictures are kept than a list shows, the ones this paint did not
    /// draw are let go.
    func end() {
        guard held.count > Self.most else { return }
        for (id, kept) in held where !used.contains(id) {
            cairo_surface_destroy(kept.picture)
            held[id] = nil
        }
    }

    func removeAll() {
        for kept in held.values { cairo_surface_destroy(kept.picture) }
        held = [:]
    }

    var count: Int { held.count }
}
