import CAdw
import CGtkShim
import Foundation

/// The play mark a video tile wears: a disc of smoked glass with a white triangle on it, painted
/// rather than set in a font. A glyph's ink sits wherever its designer put it inside the line box,
/// so a `▶` centred by GTK read a pixel or two off the middle of the picture; a path is centred to
/// the point, and the triangle carries the same small optical shift to the right that the phone's
/// mark does. Resting the pointer on the tile lifts the glass and brightens its rim, so the tile
/// answers before it is pressed.
enum PlayMarkPaint {
    /// The box the mark is drawn in and the disc inside it, in points. The box is wider than the
    /// disc so the shadow around it has somewhere to fall.
    static let box = 64.0
    static let radius = 26.0

    /// The triangle's half extents, the radius its corners are rounded by, and how far right of
    /// the middle it sits so that a shape whose weight is on its left reads as centred.
    private static let halfWidth = 8.8
    private static let halfHeight = 10.6
    private static let corner = 2.1
    private static let optical = 2.5

    /// Draws the mark in the middle of a `width` by `height` area, lit while a pointer rests on
    /// the tile it stands on.
    static func paint(_ cr: OpaquePointer, width: Double, height: Double, lit: Bool) {
        let centre = (x: width / 2, y: height / 2)
        paintShadow(cr, centre, lit: lit)
        paintGlass(cr, centre, lit: lit)
        paintTriangle(cr, centre, lit: lit)
    }

    /// A soft fall-off under the disc, so it separates from a poster whose own brightness it
    /// cannot know.
    private static func paintShadow(
        _ cr: OpaquePointer, _ centre: (x: Double, y: Double), lit: Bool
    ) {
        guard
            let halo = cairo_pattern_create_radial(
                centre.x, centre.y, radius * 0.82, centre.x, centre.y, radius + 7)
        else { return }
        cairo_pattern_add_color_stop_rgba(halo, 0, 0, 0, 0, lit ? 0.30 : 0.24)
        cairo_pattern_add_color_stop_rgba(halo, 1, 0, 0, 0, 0)
        cairo_set_source(cr, halo)
        cairo_arc(cr, centre.x, centre.y, radius + 7, 0, 2 * .pi)
        cairo_fill(cr)
        cairo_pattern_destroy(halo)
    }

    /// The disc: darker towards its foot than its crown, so it reads as glass with the light
    /// above it, a hairline of white at the rim, and a brighter arc along the top where the light
    /// catches.
    private static func paintGlass(
        _ cr: OpaquePointer, _ centre: (x: Double, y: Double), lit: Bool
    ) {
        if let glass = cairo_pattern_create_linear(
            centre.x, centre.y - radius, centre.x, centre.y + radius)
        {
            cairo_pattern_add_color_stop_rgba(glass, 0, 0, 0, 0, lit ? 0.46 : 0.55)
            cairo_pattern_add_color_stop_rgba(glass, 1, 0, 0, 0, lit ? 0.66 : 0.74)
            cairo_set_source(cr, glass)
            cairo_arc(cr, centre.x, centre.y, radius, 0, 2 * .pi)
            cairo_fill(cr)
            cairo_pattern_destroy(glass)
        }
        cairo_set_source_rgba(cr, 1, 1, 1, lit ? 0.22 : 0.12)
        cairo_set_line_width(cr, 1)
        cairo_arc(cr, centre.x, centre.y, radius - 0.5, 0, 2 * .pi)
        cairo_stroke(cr)
        cairo_set_source_rgba(cr, 1, 1, 1, lit ? 0.26 : 0.15)
        cairo_set_line_width(cr, 1.2)
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
        cairo_arc(cr, centre.x, centre.y, radius - 1.1, .pi * 1.08, .pi * 1.92)
        cairo_stroke(cr)
    }

    /// The triangle, drawn as a path pulled in at each corner and stroked by the corner radius
    /// with round joins: the stroke's outer edge lands back on the sharp triangle, so the mark is
    /// the size it was meant to be and only its corners are soft.
    private static func paintTriangle(
        _ cr: OpaquePointer, _ centre: (x: Double, y: Double), lit: Bool
    ) {
        let apex = (x: centre.x + optical, y: centre.y)
        let corners = [
            (x: apex.x + halfWidth, y: apex.y),
            (x: apex.x - halfWidth, y: apex.y + halfHeight),
            (x: apex.x - halfWidth, y: apex.y - halfHeight),
        ]
        cairo_new_path(cr)
        for index in corners.indices {
            let pulled = inset(
                corners[index], towards: corners[(index + 2) % 3],
                and: corners[(index + 1) % 3], by: corner)
            if index == 0 {
                cairo_move_to(cr, pulled.x, pulled.y)
            } else {
                cairo_line_to(cr, pulled.x, pulled.y)
            }
        }
        cairo_close_path(cr)
        cairo_set_source_rgba(cr, 1, 1, 1, lit ? 1 : 0.97)
        cairo_fill_preserve(cr)
        cairo_set_line_width(cr, corner * 2)
        cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND)
        cairo_stroke(cr)
    }

    /// A corner moved along its own bisector until each of its edges stands `radius` inside where
    /// the sharp corner's edge stood.
    private static func inset(
        _ corner: (x: Double, y: Double), towards first: (x: Double, y: Double),
        and second: (x: Double, y: Double), by radius: Double
    ) -> (x: Double, y: Double) {
        func direction(_ to: (x: Double, y: Double)) -> (x: Double, y: Double) {
            let dx = to.x - corner.x
            let dy = to.y - corner.y
            let length = max(1e-6, (dx * dx + dy * dy).squareRoot())
            return (dx / length, dy / length)
        }
        let a = direction(first)
        let b = direction(second)
        let sum = (x: a.x + b.x, y: a.y + b.y)
        let length = max(1e-6, (sum.x * sum.x + sum.y * sum.y).squareRoot())
        let half = acos(max(-1, min(1, a.x * b.x + a.y * b.y))) / 2
        let reach = radius / max(0.2, sin(half))
        return (corner.x + sum.x / length * reach, corner.y + sum.y / length * reach)
    }
}
