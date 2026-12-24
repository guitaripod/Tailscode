import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A character at the leading edge of a chip, a heading or a row: its ``BrandOutline``
/// filled in the mark's colour for the theme in use, or in the page's ink where the mark is one
/// ink by design.
enum BrandMarkView {
    /// The side of a mark beside a row's name, and of the smaller one on a heading or a chip.
    static let rowSide: Int32 = 16
    static let wordSide: Int32 = 13

    private final class Drawn {
        let mark: BrandMark
        let chip: UInt?

        init(_ mark: BrandMark, chip: UInt?) {
            self.mark = mark
            self.chip = chip
        }
    }

    /// The mark as a widget `side` points square. A mark on a chip names the chip's button, so it
    /// turns to the ink a chosen chip writes in instead of its own colour on the accent.
    static func widget(
        _ mark: BrandMark, side: Int32, chip: UnsafeMutablePointer<GtkWidget>? = nil
    ) -> UnsafeMutablePointer<GtkWidget> {
        let area = blank(side: side)
        let drawn = Drawn(mark, chip: chip.map { UInt(bitPattern: $0) })
        gtk_drawing_area_set_draw_func(
            ptr(area),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                BrandMarkView.paint(
                    cr, Unmanaged<Drawn>.fromOpaque(raw).takeUnretainedValue(),
                    side: Double(min(width, height)))
            }, Unmanaged.passRetained(drawn).toOpaque(),
            { raw in
                guard let raw else { return }
                Unmanaged<Drawn>.fromOpaque(raw).release()
            })
        return area
    }

    /// The mark before a heading's words, let down by the room the words keep above themselves so
    /// the two share a middle.
    static func heading(_ mark: BrandMark) -> UnsafeMutablePointer<GtkWidget> {
        let area = widget(mark, side: wordSide)
        Gtk.margins(area, top: 8, bottom: 0, leading: 0, trailing: 0)
        return area
    }

    /// The mark, or the room one takes where a row has none, so names keep one left edge down a
    /// list that mixes makers.
    static func slot(_ mark: BrandMark?, side: Int32) -> UnsafeMutablePointer<GtkWidget> {
        mark.map { widget($0, side: side) } ?? blank(side: side)
    }

    private static func blank(side: Int32) -> UnsafeMutablePointer<GtkWidget> {
        let area = gtk_drawing_area_new()!
        gtk_drawing_area_set_content_width(ptr(area), side)
        gtk_drawing_area_set_content_height(ptr(area), side)
        gtk_widget_set_valign(area, GTK_ALIGN_CENTER)
        gtk_widget_set_can_target(area, 0)
        gtk_widget_set_can_focus(area, 0)
        tailscode_set_accessible_hidden(area, 1)
        return area
    }

    private static func paint(_ cr: OpaquePointer, _ drawn: Drawn, side: Double) {
        let palette = MatrixTheme.palette
        let chosen =
            drawn.chip.flatMap { UnsafeMutablePointer<GtkWidget>(bitPattern: $0) }
            .map { gtk_widget_has_css_class($0, "model-scope-on") != 0 } ?? false
        let hex = chosen ? palette.onAccent : drawn.mark.hex(in: palette) ?? palette.text
        let ink = PresenceRGB(hex: hex) ?? PresenceRGB(red: 0.5, green: 0.5, blue: 0.5)
        fill(cr, drawn.mark, side: side, red: ink.red, green: ink.green, blue: ink.blue)
    }

    /// Fills `mark` in one ink over a square `side` points wide at the origin.
    static func fill(_ cr: OpaquePointer, _ mark: BrandMark, side: Double, red: Double, green: Double, blue: Double) {
        cairo_save(cr)
        cairo_scale(cr, side / BrandOutline.box, side / BrandOutline.box)
        cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD)
        for step in mark.outline.steps {
            switch step {
            case .move(let x, let y): cairo_move_to(cr, x, y)
            case .line(let x, let y): cairo_line_to(cr, x, y)
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                cairo_curve_to(cr, x1, y1, x2, y2, x, y)
            case .close: cairo_close_path(cr)
            }
        }
        cairo_set_source_rgba(cr, red, green, blue, 1)
        cairo_fill(cr)
        cairo_restore(cr)
    }
}
