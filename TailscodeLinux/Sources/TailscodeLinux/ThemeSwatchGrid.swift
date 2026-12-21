import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The theme catalog as cards: each draws its own canvas, a sliver of chat list, two lines of text
/// and the four signals, in the face the window is wearing right now. A theme is a look, and a
/// name and a sentence are a poor way to choose one.
final class ThemeSwatchGrid: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private let caption: UnsafeMutablePointer<GtkWidget>

    var captionWidget: UnsafeMutablePointer<GtkWidget> { caption }
    private var cards: [(theme: AppTheme, button: UnsafeMutablePointer<GtkWidget>, canvas: AgentsCanvas)] = []
    private let onPick: @Sendable (AppTheme) -> Void

    init(selected: String, onPick: @escaping @Sendable (AppTheme) -> Void) {
        self.onPick = onPick
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        Gtk.margins(column, 12)
        let flow = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(flow), GTK_SELECTION_NONE)
        gtk_flow_box_set_homogeneous(op(flow), 1)
        gtk_flow_box_set_min_children_per_line(op(flow), 2)
        gtk_flow_box_set_max_children_per_line(op(flow), 4)
        gtk_flow_box_set_column_spacing(op(flow), 6)
        gtk_flow_box_set_row_spacing(op(flow), 6)
        gtk_box_append(ptr(column), flow)
        caption = Gtk.label("", css: "theme-caption", wrap: true, selectable: false)
        gtk_box_append(ptr(column), caption)
        widget = column
        for theme in AppTheme.all {
            let card = makeCard(theme)
            cards.append(card)
            gtk_flow_box_append(op(flow), card.button)
        }
        select(selected)
    }

    func select(_ id: String) {
        for card in cards {
            if card.theme.id == id {
                gtk_widget_add_css_class(card.button, "theme-swatch-selected")
                gtk_label_set_text(
                    op(caption), "\(card.theme.name) — \(card.theme.blurb)")
            } else {
                gtk_widget_remove_css_class(card.button, "theme-swatch-selected")
            }
        }
    }

    /// The window flipped between its light and dark faces: every card shows the other one.
    func repaint() {
        for card in cards { card.canvas.redraw() }
    }

    private func makeCard(_ theme: AppTheme)
        -> (theme: AppTheme, button: UnsafeMutablePointer<GtkWidget>, canvas: AgentsCanvas)
    {
        let canvas = AgentsCanvas(width: 148, height: 76)
        canvas.paint = { cr, width, height in Self.paint(theme, cr, width, height) }
        let name = Gtk.label(theme.name, css: "theme-swatch-name", wrap: false, selectable: false)
        gtk_widget_set_halign(name, GTK_ALIGN_CENTER)
        let stack = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_box_append(ptr(stack), canvas.widget)
        gtk_box_append(ptr(stack), name)
        let button = gtk_button_new()!
        gtk_button_set_child(ptr(button), stack)
        gtk_widget_add_css_class(button, "theme-swatch")
        Tip.set(button, theme.blurb)
        let pick = onPick
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            pick(theme)
            self?.select(theme.id)
        }
        return (theme, button, canvas)
    }

    private static func paint(_ theme: AppTheme, _ cr: OpaquePointer, _ width: Double, _ height: Double) {
        let dark = adw_style_manager_get_dark(adw_style_manager_get_default()) != 0
        let palette = theme.palette(dark: dark).corrected()
        let ink = { (hex: String) in PartyInk(hex: hex) }
        agentsRoundedRect(cr, x: 0, y: 0, width: width, height: height, radius: 10)
        ink(palette.canvas).set(cr)
        cairo_fill(cr)
        agentsRoundedRect(cr, x: 0.5, y: 0.5, width: width - 1, height: height - 1, radius: 10)
        ink(palette.rule).set(cr)
        cairo_set_line_width(cr, 1)
        cairo_stroke(cr)

        let railWidth = width * 0.27
        if let scenery = palette.scenery {
            paintSky(scenery, cr, left: 7 + railWidth, width: width, height: height)
        }
        agentsRoundedRect(cr, x: 7, y: 7, width: railWidth, height: height - 14, radius: 6)
        ink(palette.canvasRaised).set(cr)
        cairo_fill(cr)
        for row in 0..<3 {
            let y = 15 + Double(row) * 12
            agentsRoundedRect(
                cr, x: 13, y: y, width: railWidth - 12, height: 4, radius: 2)
            ink(row == 0 ? palette.accent : palette.textDim).set(cr, alpha: row == 0 ? 1 : 0.55)
            cairo_fill(cr)
        }

        let left = 7 + railWidth + 10
        let room = width - left - 10
        agentsRoundedRect(cr, x: left, y: 14, width: room * 0.7, height: 5, radius: 2.5)
        ink(palette.text).set(cr, alpha: 0.9)
        cairo_fill(cr)
        agentsRoundedRect(cr, x: left, y: 26, width: room * 0.92, height: 4, radius: 2)
        ink(palette.textDim).set(cr, alpha: 0.7)
        cairo_fill(cr)
        agentsRoundedRect(cr, x: left, y: 34, width: room * 0.55, height: 4, radius: 2)
        ink(palette.textDim).set(cr, alpha: 0.7)
        cairo_fill(cr)
        agentsRoundedRect(cr, x: left, y: 46, width: room * 0.34, height: 10, radius: 5)
        ink(palette.accent).set(cr)
        cairo_fill(cr)

        let dots = [palette.warn, palette.danger, palette.info, palette.special]
        for (index, hex) in dots.enumerated() {
            cairo_arc(cr, left + 4 + Double(index) * 13, height - 12, 3.6, 0, 2 * .pi)
            ink(hex).set(cr)
            cairo_fill(cr)
        }
    }

    /// A theme that is a place shows the place on its card: a few of its own stars, taken from
    /// each layer in the order it draws them and scaled down, and what stands on its horizon,
    /// going down behind the card's lower edge, which is the only horizon a card has. A card is
    /// looked at rather than read, so the sky is drawn a little brighter than it is behind a
    /// conversation, where it has to stay out of the way.
    private static func paintSky(
        _ scenery: Scenery, _ cr: OpaquePointer, left: Double, width: Double, height: Double
    ) {
        cairo_save(cr)
        agentsRoundedRect(cr, x: 1, y: 1, width: width - 2, height: height - 2, radius: 9)
        cairo_clip(cr)
        if let field = scenery.field {
            let room = width - left - 6
            let shown = [5, 5, 3, 2]
            for (index, layer) in field.layers.enumerated() {
                let side = Double(layer.tile)
                let count = index < shown.count ? shown[index] : 2
                for star in field.stars(in: layer).prefix(count) {
                    let x = left + 3 + star.x / side * room
                    let y = 5 + star.y / side * (height - 10)
                    trace(layer.glint, cr, x: x, y: y, radius: max(0.6, star.radius * 0.85))
                    PartyInk(hex: star.tint).set(cr, alpha: min(1, star.alpha * 1.8))
                    cairo_fill(cr)
                }
            }
        }
        if !scenery.horizon.isEmpty {
            let scale = 0.62
            let span = HorizonBody.span(of: scenery.horizon)
            paintHorizon(
                scenery.horizon, cr, horizon: height - 1,
                leading: width - 10 - span.upperBound * scale, scale: scale)
        }
        cairo_restore(cr)
    }

    /// The horizon's bodies at `scale`, standing on the line `horizon` with nothing below it,
    /// drawn as the Apple painter draws them: a sun in its corona, a moon in its glow with the
    /// night taking its trailing part, a glint in its own light, a bow band by band.
    private static func paintHorizon(
        _ bodies: [HorizonBody], _ cr: OpaquePointer, horizon: Double, leading: Double,
        scale: Double
    ) {
        cairo_save(cr)
        cairo_rectangle(cr, 0, 0, leading + 400, horizon)
        cairo_clip(cr)
        for body in bodies {
            let x = leading + body.x * scale
            let y = horizon - body.rise * scale
            let radius = body.radius * scale
            let reach = body.reach * scale
            switch body.form {
            case .sun(let core, let corona):
                radiate(
                    cr, x: x, y: y, reach: reach,
                    stops: body.sunStops(core: core, corona: corona).map { ($0.at, $0.color, $0.alpha) })
            case .crescent(let face, let glow, _):
                radiate(cr, x: x, y: y, reach: reach, stops: body.glowStops.map { ($0.at, glow, $0.alpha) })
                let shadow = body.shadowOffset
                cairo_save(cr)
                cairo_arc(cr, x, y, radius, 0, 2 * .pi)
                cairo_clip(cr)
                cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD)
                cairo_rectangle(cr, x - radius - 2, y - radius - 2, radius * 2 + 4, radius * 2 + 4)
                cairo_new_sub_path(cr)
                cairo_arc(cr, x + shadow.x * scale, y + shadow.y * scale, radius, 0, 2 * .pi)
                PartyInk(hex: face).set(cr, alpha: body.alpha)
                cairo_fill(cr)
                cairo_restore(cr)
            case .glint(let glint, let face, let glow):
                radiate(cr, x: x, y: y, reach: reach, stops: body.glowStops.map { ($0.at, glow, $0.alpha) })
                trace(glint, cr, x: x, y: y, radius: radius)
                PartyInk(hex: face).set(cr, alpha: body.alpha)
                cairo_fill(cr)
            case .bow(let bands, let band):
                cairo_push_group(cr)
                cairo_set_line_width(cr, band * scale + 0.4)
                for (index, hex) in bands.enumerated() {
                    let arc = radius - band * scale * (Double(index) + 0.5)
                    guard arc > 0 else { break }
                    cairo_new_path(cr)
                    cairo_arc(cr, x, y, arc, 0, 2 * .pi)
                    PartyInk(hex: hex).set(cr)
                    cairo_stroke(cr)
                }
                cairo_pop_group_to_source(cr)
                cairo_paint_with_alpha(cr, body.alpha)
            }
        }
        cairo_restore(cr)
    }

    private static func radiate(
        _ cr: OpaquePointer, x: Double, y: Double, reach: Double,
        stops: [(Double, String, Double)]
    ) {
        guard !stops.isEmpty, let light = cairo_pattern_create_radial(x, y, 0, x, y, reach) else {
            return
        }
        for (offset, hex, alpha) in stops {
            let ink = PartyInk(hex: hex)
            cairo_pattern_add_color_stop_rgba(light, offset, ink.red, ink.green, ink.blue, alpha)
        }
        cairo_arc(cr, x, y, reach, 0, 2 * .pi)
        cairo_set_source(cr, light)
        cairo_fill(cr)
        cairo_pattern_destroy(light)
    }

    /// A glint's outline as the current path, or a disc for one that has none.
    private static func trace(_ glint: Glint, _ cr: OpaquePointer, x: Double, y: Double, radius: Double) {
        cairo_new_path(cr)
        guard let outline = glint.outline, let first = outline.first else {
            cairo_arc(cr, x, y, radius, 0, 2 * .pi)
            return
        }
        cairo_move_to(cr, x + first.x * radius, y + first.y * radius)
        for point in outline.dropFirst() {
            cairo_line_to(cr, x + point.x * radius, y + point.y * radius)
        }
        cairo_close_path(cr)
    }
}
