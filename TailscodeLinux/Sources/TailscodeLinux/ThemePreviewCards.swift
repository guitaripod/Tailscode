import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The two themes that are places, each as a card holding a conversation in miniature
/// (`ThemePreview`) and its name: what the welcome chooses between and what leads the catalog in
/// Settings. The lit card follows the theme wherever it was picked, because the welcome stands
/// under an open Settings window.
final class ThemePreviewCards: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    var onPick: ((AppTheme) -> Void)?
    private var cards: [(theme: AppTheme, button: UnsafeMutablePointer<GtkWidget>, canvas: AgentsCanvas)] = []
    private var observer: NSObjectProtocol?

    init(width: Double, selected: String) {
        widget = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        for theme in ThemeShelf.places.themes {
            let canvas = AgentsCanvas(
                width: Int32(width), height: Int32(width * ThemePreview.height / ThemePreview.width))
            canvas.paint = { cr, width, height in
                ThemePreviewPainter.paint(theme, cr, width: width, height: height)
            }
            let name = Gtk.label(theme.name, css: "theme-swatch-name", wrap: false, selectable: false)
            gtk_widget_set_halign(name, GTK_ALIGN_CENTER)
            let stack = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
            gtk_box_append(ptr(stack), canvas.widget)
            gtk_box_append(ptr(stack), name)
            let button = gtk_button_new()!
            gtk_button_set_child(ptr(button), stack)
            gtk_widget_add_css_class(button, "theme-swatch")
            tailscode_set_accessible_label(button, theme.name)
            tailscode_set_accessible_description(button, theme.blurb)
            Tip.set(button, theme.blurb)
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
                self?.select(theme.id)
                self?.onPick?(theme)
            }
            cards.append((theme, button, canvas))
            gtk_box_append(ptr(widget), button)
        }
        select(selected)
        observer = NotificationCenter.default.addObserver(
            forName: ThemeSelection.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            Gtk.onMain { [weak self] in self?.select(ThemeSelection.themeID) }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    var names: [String] { cards.map(\.theme.name) }

    func select(_ id: String) {
        for card in cards {
            let chosen = card.theme.id == id
            tailscode_set_accessible_pressed(card.button, chosen ? 1 : 0)
            if chosen {
                gtk_widget_add_css_class(card.button, "theme-swatch-selected")
            } else {
                gtk_widget_remove_css_class(card.button, "theme-swatch-selected")
            }
        }
    }

    func repaint() {
        for card in cards { card.canvas.redraw() }
    }
}

/// Core's miniature conversation and the sky under it, painted by Cairo in the face the window is
/// wearing now.
enum ThemePreviewPainter {
    static func paint(_ theme: AppTheme, _ cr: OpaquePointer, width: Double, height: Double) {
        let dark = adw_style_manager_get_dark(adw_style_manager_get_default()) != 0
        let palette = theme.palette(dark: dark).corrected()
        let scale = width / ThemePreview.width
        cairo_save(cr)
        cairo_scale(cr, scale, scale)
        let box = (width: ThemePreview.width, height: height / scale)
        cairo_save(cr)
        agentsRoundedRect(cr, x: 0, y: 0, width: box.width, height: box.height, radius: 9)
        cairo_clip(cr)
        PartyInk(hex: palette.canvas).set(cr)
        cairo_paint(cr)
        if let scenery = palette.scenery {
            paintSky(scenery, cr, width: box.width, height: box.height)
        }
        for mark in ThemePreview.marks(for: palette) { paint(mark, cr) }
        cairo_restore(cr)
        agentsRoundedRect(
            cr, x: 0.5, y: 0.5, width: box.width - 1, height: box.height - 1, radius: 8.5)
        PartyInk(hex: palette.rule).set(cr)
        cairo_set_line_width(cr, 1)
        cairo_stroke(cr)
        cairo_restore(cr)
    }

    private static func paint(_ mark: ThemePreview.Mark, _ cr: OpaquePointer) {
        if mark.glow > 0 { spill(mark, cr) }
        agentsRoundedRect(
            cr, x: mark.x, y: mark.y, width: mark.width, height: mark.height, radius: mark.radius)
        PartyInk(hex: mark.color).set(cr, alpha: mark.alpha)
        cairo_fill(cr)
        guard let wrap = mark.wrap else { return }
        cairo_save(cr)
        agentsRoundedRect(
            cr, x: mark.x, y: mark.y, width: mark.width, height: mark.height, radius: mark.radius)
        cairo_clip(cr)
        lay(wrap, over: mark, cr)
        cairo_restore(cr)
    }

    /// The light around a blade. Cairo has no blur, so the light is the blade's own outline laid
    /// again and again, each a little larger and all of them faint.
    private static func spill(_ mark: ThemePreview.Mark, _ cr: OpaquePointer) {
        let ink = PartyInk(hex: mark.light)
        let steps = 7
        for step in 1...steps {
            let out = mark.glow * Double(step) / Double(steps)
            agentsRoundedRect(
                cr, x: mark.x - out, y: mark.y - out, width: mark.width + out * 2,
                height: mark.height + out * 2, radius: mark.radius + out)
            ink.set(cr, alpha: 0.11)
            cairo_fill(cr)
        }
    }

    /// The scan lines or the polka dots of delegated work, and the light in the corner its edge
    /// starts from.
    private static func lay(_ wrap: Projection, over mark: ThemePreview.Mark, _ cr: OpaquePointer) {
        PartyInk(hex: mark.light).set(cr, alpha: wrap.share)
        switch wrap.pattern {
        case .scanLines:
            for y in stride(from: mark.y, to: mark.y + mark.height, by: wrap.pitch) {
                cairo_rectangle(cr, mark.x, y, mark.width, 1)
            }
        case .polkaDots:
            var row = 0
            for y in stride(from: mark.y + wrap.pitch / 4, to: mark.y + mark.height + 2, by: wrap.pitch / 2) {
                let start = mark.x + wrap.pitch / 4 + (row % 2 == 0 ? 0 : wrap.pitch / 2)
                for x in stride(from: start, to: mark.x + mark.width + 2, by: wrap.pitch) {
                    cairo_new_sub_path(cr)
                    cairo_arc(cr, x, y, Projection.dotRadius, 0, 2 * .pi)
                }
                row += 1
            }
        }
        cairo_fill(cr)
        radiate(
            cr, x: mark.x, y: mark.y, reach: hypot(mark.width, mark.height) * 0.62,
            stops: [(0, mark.light, wrap.lamp), (1, mark.light, 0)])
    }

    /// The theme's own sky, seen small: its washes, a few of its stars taken from each layer in
    /// the order it draws them, its dunes or clouds at the foot and what stands on the horizon,
    /// which is the bar's lower edge as it is in a window.
    private static func paintSky(
        _ scenery: Scenery, _ cr: OpaquePointer, width: Double, height: Double
    ) {
        for wash in scenery.washes { paint(wash, cr, width: width, height: height) }
        for (index, layer) in (scenery.field?.layers ?? []).enumerated() {
            let side = Double(layer.tile)
            let shown = index < ThemePreview.brightStars.count ? ThemePreview.brightStars[index] : 3
            for star in (scenery.field?.stars(in: layer) ?? []).prefix(shown) {
                trace(
                    layer.glint, cr, x: star.x / side * width, y: star.y / side * height,
                    radius: max(0.6, star.radius * 0.8))
                PartyInk(hex: star.tint).set(cr, alpha: min(Scenery.starAlphaCeiling, star.alpha * 1.5))
                cairo_fill(cr)
            }
        }
        cairo_save(cr)
        cairo_translate(cr, 0, height)
        cairo_scale(cr, ThemePreview.skyScale, ThemePreview.skyScale)
        for ridge in scenery.ground { paint(ridge, cr, width: width / ThemePreview.skyScale) }
        cairo_restore(cr)
        guard !scenery.horizon.isEmpty else { return }
        let span = HorizonBody.span(of: scenery.horizon)
        paintHorizon(
            scenery.horizon, cr, horizon: ThemePreview.horizon,
            leading: width - ThemePreview.horizonInset - span.upperBound * ThemePreview.horizonScale,
            scale: ThemePreview.horizonScale)
    }

    private static func paint(_ wash: SkyWash, _ cr: OpaquePointer, width: Double, height: Double) {
        let corners = [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)]
        let farthest = corners.map { hypot($0.0 - wash.x, $0.1 - wash.y) }.max() ?? 1
        cairo_save(cr)
        cairo_scale(cr, width, height)
        radiate(
            cr, x: wash.x, y: wash.y, reach: farthest * wash.reach,
            stops: [(0, wash.color, wash.alpha), (1, wash.color, 0)])
        cairo_restore(cr)
    }

    /// A ridge standing on y = 0 with everything of it above, in the sky's own points: one flat
    /// tint and a line of light along its top.
    private static func paint(_ ridge: Ridge, _ cr: OpaquePointer, width: Double) {
        cairo_new_path(cr)
        switch ridge {
        case .dune(let dune):
            let steps = 96
            for step in 0...steps {
                let angle = .pi * (1 - Double(step) / Double(steps))
                cairo_line_to(
                    cr, (dune.x + cos(angle) * dune.reach) * width, -sin(angle) * dune.height)
            }
        case .clouds(let bank):
            let puffs = bank.puffs
            for x in stride(from: -2.0, through: width + 2, by: 1) {
                cairo_line_to(cr, x, -bank.top(at: x, puffs: puffs))
            }
        }
        let top = cairo_copy_path(cr)
        cairo_line_to(cr, width + 2, 2)
        cairo_line_to(cr, -2, 2)
        cairo_close_path(cr)
        PartyInk(hex: ridge.color).set(cr, alpha: ridge.alpha)
        cairo_fill(cr)
        cairo_append_path(cr, top)
        cairo_path_destroy(top)
        PartyInk(hex: ridge.crest).set(cr, alpha: Ridge.crestAlpha)
        cairo_set_line_width(cr, Ridge.crestWidth / ThemePreview.skyScale * 0.6)
        cairo_stroke(cr)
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
