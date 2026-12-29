import CAdw
import CGtkShim
import TailscodeCore

/// The mark of a chat that waits for memory: an hourglass whose sand runs out and which then turns
/// over while the chat will go on by itself, and which stands still once it will not, or when the
/// desk asks for less movement. ``AgentsFace`` paints the same drawing in a face's corner.
///
/// It lives as long as its widget does, and it says nothing of its own to a screen reader, because
/// the heading or card it stands in says the same thing in words.
final class HourglassMark: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private let side: Double
    private let icon: ActivityIcon
    private let canvas: AgentsCanvas
    private var pose = Hourglass.still
    private var lastDrawn = -Double.infinity
    private lazy var lap = RepeatingMotion(holding: false) { [weak self] in self?.step() }

    /// Whether the sand is running, for a harness that has to prove it rather than watch it.
    var isMoving: Bool { lap.isTurning }

    private init(icon: ActivityIcon, side: Double) {
        self.icon = icon
        self.side = side
        canvas = AgentsCanvas(width: Int32(side), height: Int32(side))
        widget = canvas.widget
        gtk_widget_set_valign(widget, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(widget, GTK_ALIGN_CENTER)
        gtk_widget_set_can_target(widget, 0)
        canvas.paint = { [weak self] cr, width, height in
            guard let self else { return }
            Self.paint(
                self.pose, in: cr, x: (width - self.side) / 2, y: (height - self.side) / 2, side: self.side,
                tone: self.icon.tone)
        }
        RepeatingMotion.watch(widget) { [weak self] in self?.relay() }
    }

    /// The mark for `icon`, `side` across, kept by its own widget.
    static func held(_ icon: ActivityIcon, side: Double) -> UnsafeMutablePointer<GtkWidget> {
        let mark = HourglassMark(icon: icon, side: side)
        g_object_set_data_full(
            ptr(mark.widget), "hourglass-mark", Unmanaged.passRetained(mark).toOpaque(),
            { raw in
                guard let raw else { return }
                Unmanaged<HourglassMark>.fromOpaque(raw).release()
            })
        mark.relay()
        return mark.widget
    }

    static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    private func relay() {
        guard lap.lay(on: widget, meaning: icon.motion) else {
            pose = Hourglass.still
            canvas.redraw()
            return
        }
        lastDrawn = -.infinity
        step()
    }

    private func step() {
        let time = Self.now
        guard ActivityTuning.wantsFrame(at: time, lastDrawn: lastDrawn, rate: Hourglass.frameRate(at: time)) else { return }
        lastDrawn = time
        pose = Hourglass.pose(at: time)
        canvas.redraw()
    }

    /// Paints the hourglass in one pose, `side` across with its corner at `x`, `y`.
    static func paint(
        _ pose: Hourglass.Pose, in cr: OpaquePointer, x: Double, y: Double, side: Double, tone: ActivityTone
    ) {
        cairo_save(cr)
        cairo_translate(cr, x + side / 2, y + side / 2)
        cairo_rotate(cr, pose.rotation)
        cairo_scale(cr, side, side)
        cairo_translate(cr, -0.5, -0.5)
        AgentsInks().ink(tone).set(cr, alpha: 1)
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
        cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND)
        for sand in [Hourglass.sandAbove(pose.above), Hourglass.sandBelow(pose.above)] {
            trace(sand, in: cr)
            cairo_fill(cr)
        }
        let thread = Hourglass.falling(pose.above)
        if thread.1.y > thread.0.y {
            line(thread, width: Hourglass.thread, in: cr)
        }
        trace(Hourglass.glass, in: cr)
        cairo_set_line_width(cr, Hourglass.stroke)
        cairo_stroke(cr)
        for plate in Hourglass.plates { line(plate, width: Hourglass.stroke * 1.15, in: cr) }
        cairo_restore(cr)
    }

    private static func trace(_ points: [Hourglass.Point], in cr: OpaquePointer) {
        cairo_new_path(cr)
        for (index, point) in points.enumerated() {
            index == 0 ? cairo_move_to(cr, point.x, point.y) : cairo_line_to(cr, point.x, point.y)
        }
        cairo_close_path(cr)
    }

    private static func line(_ ends: (Hourglass.Point, Hourglass.Point), width: Double, in cr: OpaquePointer) {
        cairo_new_path(cr)
        cairo_move_to(cr, ends.0.x, ends.0.y)
        cairo_line_to(cr, ends.1.x, ends.1.y)
        cairo_set_line_width(cr, width)
        cairo_stroke(cr)
    }
}
