import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Plays a transformation as Core tells it (`PowerMoment`): the agent is lifted out of the window's
/// title to power up over the chat (`TransformationLift`), the prompt box throws its marks at the
/// impact and shudders where the level shakes the ground, light races round the window's edge and
/// meets on the blow, and the window's content takes it. This desk has no haptics to feel it with,
/// so the light, the knock and, when it is on, the sound (`AuraSpeaker`) carry it. Which of them
/// there are, and how strong, is the person's to set.
///
/// The shudder and the knock are CSS animations sampled from Core (`PowerStylesheet`), so GTK
/// plays them with nothing asked of this side; the run is one widget of render nodes (edgerun.c) laid
/// over the window for the second it lasts, fed a frame of Core's geometry on each tick of its own
/// frame clock at the display's rate, because a streak this fast stutters at the activity tempo.
/// The person asked for this moment, so a window shedding work still plays it, only without the
/// blurred glow, which is the one part whose cost grows with its reach.
final class TransformationStage: @unchecked Sendable {
    private let run: UnsafeMutablePointer<GtkWidget>
    private let overlay: UnsafeMutablePointer<GtkWidget>
    private let edge: PowerMoment.EdgeRun
    private let course: Course
    private var start = 0.0
    private var finished = false
    private var size = (width: 0.0, height: 0.0)
    private var loop: EdgeLoop?
    private lazy var clock = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }
    /// Each run keeps itself until its ring has rung, since nothing else holds a moment.
    private nonisolated(unsafe) static var playing: [ObjectIdentifier: TransformationStage] = [:]

    /// How many runs are out now, for the harness.
    static var running: Int { playing.count }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// `TAILSCODE_TRANSFORM_PACE=0.05` slows the run, the box's burst and the lifted face so a
    /// headless shot can catch them.
    static let pace = ProcessInfo.processInfo.environment["TAILSCODE_TRANSFORM_PACE"].flatMap(Double.init) ?? 1

    /// What a power is played round when it is not the box's own window: an overlay whose edge the
    /// light races round and whose content takes the blow, and how round its corners are.
    struct Surface {
        let overlay: UnsafeMutablePointer<GtkWidget>
        let corners: Double

        /// The window `widget` stands in, or nil before it stands in one.
        static func window(of widget: UnsafeMutablePointer<GtkWidget>) -> Surface? {
            TransformationStage.rootOverlay(of: widget).map {
                Surface(overlay: $0, corners: TransformationStage.cornerRadius(of: widget))
            }
        }
    }

    static func play(
        _ move: PowerMoment, from box: UnsafeMutablePointer<GtkWidget>, aura: AuraPainter,
        lift: TransformationLift.Face? = nil, on surface: Surface? = nil
    ) {
        AppLog.write(.ui, "transform to \(move.tier) lift=\(lift != nil && move.lifts)")
        PowerStylesheet.settle()
        AuraSpeaker.shared.play(move.sound)
        if move.lifts { aura.flare(after: move.impact) }
        guard RepeatingMotion.deskAllows, let surface = surface ?? Surface.window(of: box) else { return }
        if let lift, move.lifts { TransformationLift.play(lift, move: move, over: surface.overlay) }
        if let quake = move.quake { animate(box, PowerStylesheet.quakeClass(move.tier), until: quake.duration) }
        if let jolt = move.jolt, let content = gtk_overlay_get_child(op(surface.overlay)) {
            animate(content, PowerStylesheet.joltClass(move.tier), until: move.impact + jolt.duration)
        }
        guard let edge = move.edge else { return }
        let course = Course(
            origin: 0, startsAt: move.edgeStart, lasts: max(move.duration, move.edgeStart + edge.over),
            radius: surface.corners, inset: edge.glowLine / 2)
        TransformationStage(edge, course: course, over: surface.overlay).begin()
    }

    /// What a picked level does beyond the prompt box (`PowerShift`), moving it from `old`: its sound
    /// when the sounds are on, the light racing the window's edge as it races the box's, and the
    /// window taking the blow. The agent's face stays as it is until a message goes out at the level.
    /// Hands back the window's run for the next pick to end.
    static func play(
        _ shift: PowerShift, from old: PowerTier, box: UnsafeMutablePointer<GtkWidget>, on surface: Surface? = nil
    ) -> TransformationStage? {
        AuraSpeaker.shared.play(shift.sound)
        guard RepeatingMotion.deskAllows, let surface = surface ?? Surface.window(of: box) else { return nil }
        if let jolt = shift.jolt, let content = gtk_overlay_get_child(op(surface.overlay)) {
            animate(
                content, PowerStylesheet.joltClass(from: old, to: shift.tier), until: shift.swellAt + jolt.duration)
        }
        return shift.edge.map { edge in
            let course = Course(
                origin: 0, startsAt: 0, lasts: shift.duration, radius: surface.corners, inset: edge.glowLine / 2)
            return race(edge, course: course, over: surface.overlay)
        }
    }

    /// Where a run goes and for how long: where on the edge its streaks set out, as a share of the
    /// edge from the middle of its bottom, when they leave and when the whole of it is over, in
    /// seconds from the start, and the rounded rectangle they follow.
    struct Course {
        let origin: Double
        let startsAt: Double
        let lasts: Double
        let radius: Double
        let inset: Double
    }

    /// Races `edge` round the overlay `overlay` lays over, for the prompt box's answer to a picked
    /// level (`PowerShift`); the stage it hands back can be ended early by the next pick.
    static func race(
        _ edge: PowerMoment.EdgeRun, course: Course, over overlay: UnsafeMutablePointer<GtkWidget>
    ) -> TransformationStage {
        let stage = TransformationStage(edge, course: course, over: overlay)
        stage.begin()
        return stage
    }

    private init(
        _ edge: PowerMoment.EdgeRun, course: Course, over overlay: UnsafeMutablePointer<GtkWidget>
    ) {
        self.edge = edge
        self.course = course
        self.overlay = overlay
        run = tailscode_edge_run_new()
        let metal = edge.metal.flatMap { [$0.red, $0.green, $0.blue] }
        let glow = [edge.glow.red, edge.glow.green, edge.glow.blue]
        let hot = [edge.hot.red, edge.hot.green, edge.hot.blue]
        tailscode_edge_run_style(
            run, metal, Int32(edge.metal.count), glow, hot, edge.line, edge.glowLine,
            CascadeBudget.budget.pulses ? 1 : 0)
        gtk_widget_set_opacity(run, edge.light)
    }

    private func begin() {
        Self.playing[ObjectIdentifier(self)] = self
        g_object_ref(UnsafeMutableRawPointer(overlay))
        gtk_overlay_add_overlay(op(overlay), run)
        Gtk.whenGone(run) { [weak self] in self?.finish() }
        start = Self.now
        guard clock.lay(on: run, meaning: .working) else { return finish() }
    }

    /// Takes the run away before its time, for a pick that replaces the one it answered.
    func end() { finish() }

    private func finish() {
        guard !finished else { return }
        finished = true
        Gtk.take(run, off: overlay)
        clock.lift()
        g_object_unref(UnsafeMutableRawPointer(overlay))
        Self.playing[ObjectIdentifier(self)] = nil
    }

    private func step() {
        let elapsed = (Self.now - start) * Self.pace
        guard elapsed < course.lasts else { return finish() }
        let width = Double(gtk_widget_get_width(run))
        let height = Double(gtk_widget_get_height(run))
        guard width > 0, height > 0 else { return }
        let inset = course.inset
        let origin = course.origin
        if loop == nil || size != (width, height) {
            size = (width, height)
            let fitted = EdgeLoop(
                width: width - 2 * inset, height: height - 2 * inset, radius: max(0, course.radius - inset))
            loop = fitted
            let whole = Self.flat(fitted.points(from: 0, to: 1, clockwise: true, step: 6), inset: inset)
            tailscode_edge_run_loop(run, whole, Int32(whole.count / 2))
        }
        guard let loop else { return }
        let time = elapsed - course.startsAt
        var bodies: [Double] = []
        var bodyCounts: [Int32] = []
        var heads: [Double] = []
        var headCounts: [Int32] = []
        var glints: [Double] = []
        for clockwise in [true, false] {
            if let span = edge.span(at: time) {
                let body = Self.flat(
                    loop.points(from: origin + span.from, to: origin + span.to, clockwise: clockwise, step: 4),
                    inset: inset)
                bodies += body
                bodyCounts.append(Int32(body.count / 2))
                let head = Self.flat(
                    loop.points(
                        from: origin + max(span.from, span.to - 0.012), to: origin + span.to, clockwise: clockwise,
                        step: 2),
                    inset: inset)
                heads += head
                headCounts.append(Int32(head.count / 2))
            }
            for glint in edge.glints(at: time) {
                let place = loop.point(at: origin + glint.at, clockwise: clockwise)
                glints += [place.x + inset, place.y + inset, glint.light]
            }
        }
        write(at: time, on: loop)
        let sheen = 90 * max(0, time) / (edge.run + edge.ring)
        tailscode_edge_run_frame(
            run, bodies, bodyCounts, Int32(bodyCounts.count), heads, headCounts, Int32(headCounts.count),
            edge.ringing(at: time), glints, Int32(glints.count / 3), sheen)
    }

    /// What the streaks have left written along the edge by `time`, leaning into the window, since
    /// nothing is drawn past its edge.
    private func write(at time: Double, on loop: EdgeLoop) {
        guard !edge.marks.isEmpty else { return }
        var points: [Double] = [], counts: [Int32] = [], lights: [Double] = []
        for mark in edge.marks {
            let light = mark.light(at: time)
            guard light > 0 else { continue }
            for stroke in mark.strokes(on: loop, from: course.origin, leaping: -1) {
                points += Self.flat(stroke, inset: course.inset)
                counts.append(Int32(stroke.count))
                lights.append(light)
            }
        }
        let ink = edge.markInk(dark: MatrixTheme.palette.isDark)
        tailscode_edge_run_marks(
            run, points, counts, lights, Int32(counts.count), [ink.line.red, ink.line.green, ink.line.blue],
            [ink.light.red, ink.light.green, ink.light.blue])
    }

    private static func flat(_ points: [(x: Double, y: Double)], inset: Double) -> [Double] {
        points.flatMap { [$0.x + inset, $0.y + inset] }
    }

    /// The box's shudder and the knock on the window's content, played by the stylesheet's keyframes
    /// for `name`, which wait for the impact themselves where there is one, and taken off again once
    /// they have played so the next climb can play them again. The run's light is laid over the
    /// content, so it stays on the window's corners while the rest takes the blow.
    private static func animate(_ widget: UnsafeMutablePointer<GtkWidget>, _ name: String, until end: Double) {
        Gtk.removeClass(widget, name)
        Gtk.addClass(widget, name)
        let held = Gtk.WeakWidget(widget)
        Gtk.after(UInt32(end * 1000) + 50) {
            guard let widget = held.widget else { return }
            Gtk.removeClass(widget, name)
        }
    }

    /// The outermost overlay above the box, which on the main window is laid over everything in it
    /// and on the quick ask over the whole card.
    private static func rootOverlay(of widget: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
        var found = gtk_widget_get_ancestor(widget, gtk_overlay_get_type())
        while let current = found, let parent = gtk_widget_get_parent(current),
            let higher = gtk_widget_get_ancestor(parent, gtk_overlay_get_type())
        {
            found = higher
        }
        return found
    }

    /// How round the window's corners are: square when it fills its screen, else the corners
    /// libadwaita gives a window.
    private static func cornerRadius(of widget: UnsafeMutablePointer<GtkWidget>) -> Double {
        guard let window = gtk_widget_get_ancestor(widget, gtk_window_get_type()) else { return 12 }
        let filled = gtk_window_is_maximized(ptr(window)) != 0 || gtk_window_is_fullscreen(ptr(window)) != 0
        return filled ? 0 : 12
    }
}
