import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A colour as cairo takes it, read from the same hex the stylesheet is written from, so bars
/// drawn here and a ring drawn by CSS are one hue.
struct PartyInk: Sendable, Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(hex: String) {
        let channels = Contrast.channels(hex)
        self.init(
            red: channels?.red ?? 0.5, green: channels?.green ?? 0.5, blue: channels?.blue ?? 0.5)
    }

    func mixed(with other: PartyInk, _ amount: Double) -> PartyInk {
        PartyInk(
            red: red + (other.red - red) * amount, green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount)
    }

    func lifted(_ amount: Double) -> PartyInk { mixed(with: .white, amount) }

    func sunk(_ amount: Double) -> PartyInk { mixed(with: .black, amount) }

    var hex: String { Contrast.hex(red: red, green: green, blue: blue) }

    static let white = PartyInk(red: 1, green: 1, blue: 1)
    static let black = PartyInk(red: 0, green: 0, blue: 0)
}

/// Who stands for a model on a card: the creature drawn for its maker, in the creature's own colour
/// over a soft light of it, the same one the lists, the iPhone and the iPad show. A model nobody
/// here can place is a dotted circle. Drawn with cairo at whatever size the surface gives it, and
/// drawn again only when what it shows changes.
final class PartyFigure: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private(set) var mark: MarkLook?
    private(set) var inUse = false

    init(size: Int32) {
        widget = gtk_drawing_area_new()!
        gtk_widget_set_size_request(widget, size, size)
        gtk_widget_set_halign(widget, GTK_ALIGN_START)
        gtk_widget_set_valign(widget, GTK_ALIGN_START)
        gtk_widget_set_can_target(widget, 0)
        gtk_widget_set_can_focus(widget, 0)
        tailscode_set_accessible_hidden(widget, 1)
        _ = Gtk.releaseInstalled
        let held = Unmanaged.passRetained(self).toOpaque()
        gtk_drawing_area_set_draw_func(
            ptr(widget),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                Unmanaged<PartyFigure>.fromOpaque(raw).takeUnretainedValue()
                    .paint(cr, width: Double(width), height: Double(height))
            }, held,
            { raw in
                guard let raw else { return }
                Unmanaged<PartyFigure>.fromOpaque(raw).release()
            })
    }

    func show(_ mark: MarkLook?, inUse: Bool) {
        guard mark != self.mark || inUse != self.inUse else { return }
        self.mark = mark
        self.inUse = inUse
        gtk_widget_queue_draw(widget)
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        let side = min(width, height)
        guard let mark else { return paintUnplaced(cr, width: width, height: height, radius: side / 2 - 2) }
        let ink = PartyInk(hex: mark.hex(in: MatrixTheme.palette) ?? MatrixTheme.palette.text)
        if let light = cairo_pattern_create_radial(width / 2, height / 2, 0, width / 2, height / 2, side / 2) {
            cairo_pattern_add_color_stop_rgba(light, 0, ink.red, ink.green, ink.blue, inUse ? 0.34 : 0.16)
            cairo_pattern_add_color_stop_rgba(light, 1, ink.red, ink.green, ink.blue, 0)
            cairo_set_source(cr, light)
            cairo_paint(cr)
            cairo_pattern_destroy(light)
        }
        cairo_save(cr)
        cairo_translate(cr, (width - side) / 2, (height - side) / 2)
        BrandMarkView.fill(cr, mark, side: side, scale: tailscode_widget_device_scale(widget)) { PartyInk(hex: $0.hex(in: MatrixTheme.palette) ?? MatrixTheme.palette.text) }
        cairo_restore(cr)
    }

    private func paintUnplaced(_ cr: OpaquePointer, width: Double, height: Double, radius: Double) {
        let ink = PartyInk(hex: MatrixTheme.palette.textDim)
        cairo_new_path(cr)
        cairo_arc(cr, width / 2, height / 2, radius, 0, 2 * .pi)
        cairo_set_source_rgba(cr, ink.red, ink.green, ink.blue, 0.8)
        cairo_set_line_width(cr, 1.8)
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
        var dash = [0.1, 4.0]
        cairo_set_dash(cr, &dash, 2, 0)
        cairo_stroke(cr)
        cairo_set_dash(cr, nil, 0, 0)
    }
}

/// The five bars of a level, 3 points wide and 5 to 13 tall, the first `lit` of them in the
/// house's hue and the rest in the dim register.
final class PartyBars: @unchecked Sendable {
    static let heights: [Double] = [5, 7, 9, 11, 13]
    static let width: Int32 = 23
    static let height: Int32 = 13
    let widget: UnsafeMutablePointer<GtkWidget>
    private(set) var lit = 0
    private(set) var ink = PartyInk(hex: "#888888")

    init() {
        widget = gtk_drawing_area_new()!
        gtk_widget_set_size_request(widget, Self.width, Self.height)
        gtk_widget_set_halign(widget, GTK_ALIGN_END)
        gtk_widget_set_valign(widget, GTK_ALIGN_END)
        gtk_widget_set_can_target(widget, 0)
        gtk_widget_set_can_focus(widget, 0)
        tailscode_set_accessible_hidden(widget, 1)
        _ = Gtk.releaseInstalled
        let held = Unmanaged.passRetained(self).toOpaque()
        gtk_drawing_area_set_draw_func(
            ptr(widget),
            { _, cr, _, height, raw in
                guard let cr, let raw else { return }
                Unmanaged<PartyBars>.fromOpaque(raw).takeUnretainedValue()
                    .paint(cr, height: Double(height))
            }, held,
            { raw in
                guard let raw else { return }
                Unmanaged<PartyBars>.fromOpaque(raw).release()
            })
    }

    func show(lit: Int, hex: String) {
        let next = PartyInk(hex: hex)
        guard lit != self.lit || next != ink else { return }
        self.lit = lit
        ink = next
        gtk_widget_queue_draw(widget)
    }

    private func paint(_ cr: OpaquePointer, height: Double) {
        let quiet = PartyInk(hex: MatrixTheme.palette.textDim)
        for (index, bar) in Self.heights.enumerated() {
            let x = Double(index) * 5
            let on = index < lit
            let colour = on ? ink : quiet
            cairo_set_source_rgba(cr, colour.red, colour.green, colour.blue, on ? 1 : 0.28)
            cairo_new_path(cr)
            cairo_rectangle(cr, x, height - bar, 3, bar)
            cairo_fill(cr)
        }
    }
}
