import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A reply Clean holds until it is tidied, drawn where its words will land as motes of light, one
/// for each word held, over the lines the tidied version will take (`CleanMotes`), each a disc with
/// the halo the phone's and the Mac's shader give it. The motes are placed by Core against
/// `CleanHolding.since`, so a row rebuilt on a streamed token carries on where it was. A desk that
/// asks for less motion gets one still frame in the final inks.
final class CleanHoldingRow: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private let canvas = gtk_drawing_area_new()!
    private let holding: CleanHolding
    private var lastDrawn = 0.0
    private var step = 0.0
    private var measuredOnScreen = false
    private lazy var lap = RepeatingMotion(holding: false) { [weak self] in self?.tick() }

    private final class Holder: @unchecked Sendable {
        let row: CleanHoldingRow
        init(_ row: CleanHoldingRow) { self.row = row }
    }

    init(_ holding: CleanHolding) {
        self.holding = holding
        widget = Gtk.groupBox(GTK_ORIENTATION_VERTICAL, spacing: 0, spoken: holding.spoken)
        Gtk.addClass(widget, "clean-holding")
        Tip.set(widget, holding.spoken)
        Gtk.addClass(canvas, "agent-text")
        gtk_widget_set_hexpand(canvas, 1)
        gtk_widget_set_can_target(canvas, 0)
        gtk_widget_set_focusable(canvas, 0)
        tailscode_set_accessible_hidden(canvas, 1)
        gtk_box_append(ptr(widget), canvas)
        measure()
        _ = Gtk.releaseInstalled
        let box = Unmanaged.passRetained(Holder(self)).toOpaque()
        gtk_drawing_area_set_draw_func(
            ptr(canvas),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                Unmanaged<Holder>.fromOpaque(raw).takeUnretainedValue().row
                    .paint(cr, width: Double(width), height: Double(height))
            }, box,
            { raw in
                guard let raw else { return }
                Unmanaged<Holder>.fromOpaque(raw).release()
            })
        relay()
        RepeatingMotion.watch(canvas) { [weak self] in self?.relay() }
    }

    /// One line of the answer's own type, as the transcript sets it, so the words land where the
    /// motes stood.
    private func measure() {
        guard let layout = gtk_widget_create_pango_layout(canvas, "Xg") else { return }
        defer { g_object_unref(UnsafeMutableRawPointer(layout)) }
        var height: Int32 = 0
        pango_layout_get_pixel_size(layout, nil, &height)
        let measured = (Double(height) * Typography.spec(.answer).lineHeight).rounded()
        guard measured > 0, measured != step else { return }
        step = measured
        gtk_drawing_area_set_content_height(ptr(canvas), Int32(step * Double(holding.lineWidths.count)))
    }

    /// Lays the lap when the desk allows motion. Without it the still frame is drawn again once
    /// the hold may show, since one drawn before is empty.
    private func relay() {
        if lap.lay(on: canvas, meaning: .working) { return }
        gtk_widget_queue_draw(canvas)
        let wait = holding.delay(at: Date())
        guard wait > 0 else { return }
        let held = Gtk.WeakWidget(canvas)
        Gtk.after(UInt32(wait * 1000) + 20) {
            Gtk.onMain {
                guard let canvas = held.widget else { return }
                gtk_widget_queue_draw(canvas)
            }
        }
    }

    private func tick() {
        let time = AgentsMiniOrb.now
        guard time - lastDrawn >= 1 / Double(CleanMotes.tempo) - 0.004,
            ActivityTuning.wantsFrame(at: time, lastDrawn: lastDrawn)
        else { return }
        lastDrawn = time
        gtk_widget_queue_draw(canvas)
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        if !measuredOnScreen {
            measure()
            measuredOnScreen = true
        }
        guard step > 0 else { return }
        let palette = MatrixTheme.palette
        let ink = PartyInk(hex: palette.text)
        let model = PartyInk(hex: palette.special)
        let motes = CleanMotes.frame(holding, width: width, step: step, at: Date(), still: !lap.isTurning)
        for mote in motes where mote.alpha > 0.004 {
            let red = ink.red + (model.red - ink.red) * mote.tint
            let green = ink.green + (model.green - ink.green) * mote.tint
            let blue = ink.blue + (model.blue - ink.blue) * mote.tint
            let bright = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            let peak = mote.alpha * min(1, mote.glow * 0.55 * (0.35 + 0.65 * bright))
            if peak > 0.03 {
                halo(cr, mote, peak: peak, red: red, green: green, blue: blue)
            }
            cairo_set_source_rgba(cr, red, green, blue, mote.alpha)
            cairo_arc(cr, mote.x, mote.y, mote.radius, 0, 2 * .pi)
            cairo_fill(cr)
        }
    }

    /// The light a lit mote spills, the shader's gaussian as a radial gradient spent before
    /// `reach`. `peak` is already weaker in a dark ink, whose halo on a light page reads as a
    /// smudge, and a halo too faint to see is never drawn, since a gradient is most of what a
    /// mote costs the CPU.
    private func halo(
        _ cr: OpaquePointer, _ mote: CleanMote, peak: Double, red: Double, green: Double, blue: Double
    ) {
        let reach = mote.radius * (1 + mote.glow * 2.6) + 1
        guard let light = cairo_pattern_create_radial(mote.x, mote.y, 0, mote.x, mote.y, reach) else { return }
        defer { cairo_pattern_destroy(light) }
        for stop in stride(from: 0.0, through: 1.0, by: 0.25) {
            let spread = stop / 0.5
            cairo_pattern_add_color_stop_rgba(light, stop, red, green, blue, peak * exp(-spread * spread))
        }
        cairo_set_source(cr, light)
        cairo_arc(cr, mote.x, mote.y, reach, 0, 2 * .pi)
        cairo_fill(cr)
    }
}

extension TranscriptRow {
    /// A reply held until it is tidied, in its place.
    static func cleanHolding(_ holding: CleanHolding) -> UnsafeMutablePointer<GtkWidget> {
        CleanHoldingRow(holding).widget
    }
}
