import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A reply Clean holds until it is tidied, drawn where its words will land: one quiet line counting
/// the words held, over ghost lines the length the tidied version will read, a soft light crossing
/// them line by line, neutral while the agent writes and in the model's ink once a model tidies.
/// Every motion is read from the clock against `CleanHolding.since`, so a row rebuilt on a
/// streamed token carries on where it was instead of starting again.
final class CleanHoldingRow: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private let ghost = gtk_drawing_area_new()!
    private let holding: CleanHolding
    private var lastDrawn = 0.0
    private var step = 0.0
    private lazy var lap = RepeatingMotion(holding: false) { [weak self] in self?.tick() }

    private final class Holder: @unchecked Sendable {
        let row: CleanHoldingRow
        init(_ row: CleanHoldingRow) { self.row = row }
    }

    init(_ holding: CleanHolding) {
        self.holding = holding
        widget = Gtk.groupBox(GTK_ORIENTATION_VERTICAL, spacing: 4, spoken: holding.spoken)
        Gtk.addClass(widget, "clean-holding")
        let caption = Gtk.label(
            holding.line, css: holding.isTidying ? "clean-line-model" : "clean-line", selectable: false)
        gtk_widget_set_halign(caption, GTK_ALIGN_START)
        Tip.set(caption, holding.spoken)
        gtk_box_append(ptr(widget), caption)
        Gtk.addClass(ghost, "agent-text")
        gtk_widget_set_hexpand(ghost, 1)
        gtk_widget_set_can_target(ghost, 0)
        gtk_widget_set_focusable(ghost, 0)
        tailscode_set_accessible_hidden(ghost, 1)
        gtk_box_append(ptr(widget), ghost)
        measure()
        _ = Gtk.releaseInstalled
        let box = Unmanaged.passRetained(Holder(self)).toOpaque()
        gtk_drawing_area_set_draw_func(
            ptr(ghost),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                Unmanaged<Holder>.fromOpaque(raw).takeUnretainedValue().row
                    .paint(cr, width: Double(width), height: Double(height))
            }, box,
            { raw in
                guard let raw else { return }
                Unmanaged<Holder>.fromOpaque(raw).release()
            })
        gtk_widget_set_opacity(widget, holding.opacity(at: Date()))
        relay()
        RepeatingMotion.watch(ghost) { [weak self] in self?.relay() }
    }

    /// One line of the answer's own type, as the transcript sets it, so the words land where the
    /// ghost stood.
    private func measure() {
        guard let layout = gtk_widget_create_pango_layout(ghost, "Xg") else { return }
        defer { g_object_unref(UnsafeMutableRawPointer(layout)) }
        var height: Int32 = 0
        pango_layout_get_pixel_size(layout, nil, &height)
        let measured = (Double(height) * Typography.spec(.answer).lineHeight).rounded()
        guard measured > 0, measured != step else { return }
        step = measured
        gtk_drawing_area_set_content_height(ptr(ghost), Int32(step * Double(holding.lineWidths.count)))
    }

    /// Lays the lap when the desk allows motion. Without it the light stays off and the row only
    /// waits out `CleanHolding.appearsAfter` before it stands.
    private func relay() {
        if lap.lay(on: ghost, meaning: .working) { return }
        let wait = holding.delay(at: Date())
        guard wait > 0 else {
            gtk_widget_set_opacity(widget, 1)
            gtk_widget_queue_draw(ghost)
            return
        }
        let held = Gtk.WeakWidget(widget)
        Gtk.after(UInt32(wait * 1000) + 1) {
            Gtk.onMain {
                guard let widget = held.widget else { return }
                gtk_widget_set_opacity(widget, 1)
            }
        }
    }

    private func tick() {
        let time = AgentsMiniOrb.now
        guard ActivityTuning.wantsFrame(at: time, lastDrawn: lastDrawn) else { return }
        lastDrawn = time
        gtk_widget_set_opacity(widget, holding.opacity(at: Date()))
        gtk_widget_queue_draw(ghost)
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        measure()
        guard step > 0 else { return }
        let palette = MatrixTheme.palette
        let text = PartyInk(hex: palette.text)
        let ink = holding.isTidying ? PartyInk(hex: palette.special) : text
        let peak = holding.lightAlpha
        let bar = (step * 0.36).rounded()
        let moving = lap.isTurning
        let now = Date()
        for (index, share) in holding.lineWidths.enumerated() {
            let lineWidth = (width * share).rounded()
            let y = Double(index) * step + (step - bar) / 2
            BrainPainter.round(cr, 0, y, lineWidth, bar, bar / 2)
            cairo_set_source_rgba(cr, ink.red, ink.green, ink.blue, holding.baseAlpha)
            cairo_fill_preserve(cr)
            guard moving else {
                cairo_new_path(cr)
                continue
            }
            let phase = holding.sweepPhase(line: index, at: now)
            let centre = CleanHolding.sweepCentre(phase * phase * (3 - 2 * phase)) * lineWidth
            let band = max(24, lineWidth * CleanHolding.sweepBand)
            guard let light = cairo_pattern_create_linear(centre - band / 2, 0, centre + band / 2, 0) else {
                cairo_new_path(cr)
                continue
            }
            cairo_pattern_add_color_stop_rgba(light, 0, ink.red, ink.green, ink.blue, 0)
            cairo_pattern_add_color_stop_rgba(light, 0.5, ink.red, ink.green, ink.blue, peak)
            cairo_pattern_add_color_stop_rgba(light, 1, ink.red, ink.green, ink.blue, 0)
            cairo_set_source(cr, light)
            cairo_fill(cr)
            cairo_pattern_destroy(light)
        }
    }
}

extension TranscriptRow {
    /// A reply held until it is tidied, in its place.
    static func cleanHolding(_ holding: CleanHolding) -> UnsafeMutablePointer<GtkWidget> {
        CleanHoldingRow(holding).widget
    }
}
