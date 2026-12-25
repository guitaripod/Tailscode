import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A character at the leading edge of a chip, a heading or a row: as it was sculpted where it is large
/// enough for that to be seen, and otherwise its ``BrandOutline`` filled in the mark's colour for the
/// theme in use, or in the page's ink where the mark is one ink by design.
enum BrandMarkView {
    /// The side of a mark beside a row's name, and of the smaller one on a heading or a chip.
    static let rowSide: Int32 = 16
    static let wordSide: Int32 = 13

    private final class Drawn {
        let look: MarkLook
        let chip: UInt?
        let area: UInt

        init(_ look: MarkLook, chip: UInt?, area: UInt) {
            self.look = look
            self.chip = chip
            self.area = area
        }

        deinit { SculptPaint.forget(area) }
    }

    /// The mark as a widget `side` points square. A mark on a chip names the chip's button, so it
    /// turns to the ink a chosen chip writes in instead of its own colour on the accent.
    static func widget(
        _ look: MarkLook, side: Int32, chip: UnsafeMutablePointer<GtkWidget>? = nil
    ) -> UnsafeMutablePointer<GtkWidget> {
        let area = blank(side: side)
        let drawn = Drawn(look, chip: chip.map { UInt(bitPattern: $0) }, area: UInt(bitPattern: area))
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
    static func heading(_ look: MarkLook) -> UnsafeMutablePointer<GtkWidget> {
        let area = widget(look, side: wordSide)
        Gtk.margins(area, top: 8, bottom: 0, leading: 0, trailing: 0)
        return area
    }

    /// The mark, or the room one takes where a row has none, so names keep one left edge down a
    /// list that mixes makers.
    static func slot(_ look: MarkLook?, side: Int32) -> UnsafeMutablePointer<GtkWidget> {
        look.map { widget($0, side: side) } ?? blank(side: side)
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
        let area = UnsafeMutablePointer<GtkWidget>(bitPattern: drawn.area)
        let scale = chosen ? nil : area.map { tailscode_widget_device_scale($0) }
        if let scale, let area { SculptPaint.await(drawn.look.mark, side: side * scale, for: area) }
        fill(cr, drawn.look, side: side, scale: scale) { mark in
            PartyInk(hex: chosen ? palette.onAccent : mark.hex(in: palette) ?? palette.text)
        }
    }

    /// Fills a look over a square `side` points wide at the origin: the character, and where it wears
    /// a decoration, a round cut out of it for the second one to stand in (`MarkLook.Layout`). `scale` is how many
    /// pixels a point is across where the characters may be drawn as they were sculpted, and nil on a ground that
    /// is already a colour, where one ink says more.
    static func fill(_ cr: OpaquePointer, _ look: MarkLook, side: Double, scale: Double?, ink: (BrandMark) -> PartyInk) {
        func place(_ mark: BrandMark, in square: MarkLook.Layout.Square) {
            if let scale, SculptPaint.lay(.rest(mark), in: cr, at: (square.x, square.y, square.side / 24), scale: scale) { return }
            Self.place(cr, mark, in: square, ink: ink(mark))
        }
        guard let badge = look.badge else {
            place(look.mark, in: MarkLook.Layout.mark(side: side, hasBadge: false))
            return
        }
        cairo_push_group(cr)
        place(look.mark, in: MarkLook.Layout.mark(side: side, hasBadge: true))
        let cut = MarkLook.Layout.cut(side: side)
        cairo_new_path(cr)
        cairo_arc(cr, cut.x + cut.side / 2, cut.y + cut.side / 2, cut.side / 2, 0, 2 * .pi)
        cairo_set_operator(cr, CAIRO_OPERATOR_DEST_OUT)
        cairo_set_source_rgba(cr, 0, 0, 0, 1)
        cairo_fill(cr)
        cairo_set_operator(cr, CAIRO_OPERATOR_OVER)
        place(badge, in: MarkLook.Layout.badge(side: side))
        cairo_pop_group_to_source(cr)
        cairo_paint(cr)
    }

    private static func place(_ cr: OpaquePointer, _ mark: BrandMark, in square: MarkLook.Layout.Square, ink: PartyInk) {
        cairo_save(cr)
        cairo_translate(cr, square.x, square.y)
        fill(cr, mark, side: square.side, red: ink.red, green: ink.green, blue: ink.blue)
        cairo_restore(cr)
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
