import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Plays a transformation: the agent is lifted out of the window's title to power up over the chat
/// (`TransformationLift`), the prompt box throws its bolts at the impact and shudders for the form
/// that shakes the ground, for the god forms streaks of polished metal race round the window's edge
/// and slam together on the blow, and from the third form up the window's content takes it. This
/// desk has no haptics to feel it with, so the light, the knock and, when it is on, the sound
/// (`AuraSpeaker`) carry it.
///
/// The shudder and the knock are CSS animations sampled once from Core (`MatrixStylesheet.quakeRules`,
/// `MatrixStylesheet.joltRules`), so GTK
/// plays it with nothing asked of this side; the run is one widget of render nodes (edgerun.c) laid
/// over the window for the second it lasts, fed a frame of Core's geometry on each tick of its own
/// frame clock at the display's rate, because a streak this fast stutters at the activity tempo.
/// The person asked for this moment, so a window shedding work still plays it, only without the
/// blurred glow, which is the one part whose cost grows with its reach.
final class TransformationStage {
    private let run: UnsafeMutablePointer<GtkWidget>
    private let overlay: UnsafeMutablePointer<GtkWidget>
    private let edge: AuraTransformation.EdgeRun
    private let course: Course
    private var start = 0.0
    private var finished = false
    private var size = (width: 0.0, height: 0.0)
    private var loop: EdgeLoop?
    private lazy var clock = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }
    /// Each run keeps itself until its ring has rung, since nothing else holds a moment.
    private nonisolated(unsafe) static var playing: [ObjectIdentifier: TransformationStage] = [:]

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// `TAILSCODE_TRANSFORM_PACE=0.05` slows the run, the box's burst and the lifted face so a
    /// headless shot can catch them.
    static let pace = ProcessInfo.processInfo.environment["TAILSCODE_TRANSFORM_PACE"].flatMap(Double.init) ?? 1

    static func play(
        _ move: AuraTransformation, from box: UnsafeMutablePointer<GtkWidget>, aura: AuraPainter,
        lift: TransformationLift.Face? = nil
    ) {
        AppLog.write(.ui, "transform to \(move.form) lift=\(lift != nil)")
        AuraSpeaker.shared.play(move)
        aura.flare(after: move.impact)
        guard RepeatingMotion.deskAllows else { return }
        if let lift, let overlay = rootOverlay(of: box) { TransformationLift.play(lift, move: move, over: overlay) }
        if move.quake != nil { shudder(box, for: move.quake?.duration ?? 0) }
        if let jolt = move.jolt, let content = rootOverlay(of: box).flatMap({ gtk_overlay_get_child(op($0)) }) {
            knock(content, MatrixStylesheet.joltClass(move.form), until: move.impact + jolt.duration)
        }
        guard let edge = move.edge, let overlay = rootOverlay(of: box) else { return }
        let course = Course(
            origin: 0, startsAt: move.edgeStart, lasts: move.duration, radius: cornerRadius(of: box),
            inset: edge.glowLine / 2)
        TransformationStage(edge, course: course, over: overlay).begin()
    }

    /// What a picked level does beyond the prompt box (`AuraShift`): its sound when the sounds are
    /// on, the god forms' metal racing the window's edge as it races the box's, and from the third
    /// form up the window taking the blow. The agent's face stays as it is until a message goes out
    /// at the level. Hands back the window's run for the next pick to end.
    static func play(_ shift: AuraShift, from box: UnsafeMutablePointer<GtkWidget>) -> TransformationStage? {
        AuraSpeaker.shared.play(shift)
        guard RepeatingMotion.deskAllows, let overlay = rootOverlay(of: box) else { return nil }
        if let jolt = shift.jolt, let content = gtk_overlay_get_child(op(overlay)) {
            knock(
                content, MatrixStylesheet.joltClass(shift.form, picked: true), until: shift.swellAt + jolt.duration)
        }
        return shift.edge.map { edge in
            let course = Course(
                origin: 0, startsAt: 0, lasts: shift.duration, radius: cornerRadius(of: box), inset: edge.glowLine / 2)
            return race(edge, course: course, over: overlay)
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
    /// level (`AuraShift`); the stage it hands back can be ended early by the next pick.
    static func race(
        _ edge: AuraTransformation.EdgeRun, course: Course, over overlay: UnsafeMutablePointer<GtkWidget>
    ) -> TransformationStage {
        let stage = TransformationStage(edge, course: course, over: overlay)
        stage.begin()
        return stage
    }

    private init(
        _ edge: AuraTransformation.EdgeRun, course: Course, over overlay: UnsafeMutablePointer<GtkWidget>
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
    }

    private func begin() {
        Self.playing[ObjectIdentifier(self)] = self
        g_object_ref(UnsafeMutableRawPointer(overlay))
        gtk_overlay_add_overlay(op(overlay), run)
        start = Self.now
        guard clock.lay(on: run, meaning: .working) else { return finish() }
    }

    /// Takes the run away before its time, for a pick that replaces the one it answered.
    func end() { finish() }

    private func finish() {
        guard !finished else { return }
        finished = true
        clock.lift()
        gtk_overlay_remove_overlay(op(overlay), run)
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
        let sheen = 90 * max(0, time) / (edge.run + edge.ring)
        tailscode_edge_run_frame(
            run, bodies, bodyCounts, Int32(bodyCounts.count), heads, headCounts, Int32(headCounts.count),
            edge.ringing(at: time), glints, Int32(glints.count / 3), sheen)
    }

    private static func flat(_ points: [(x: Double, y: Double)], inset: Double) -> [Double] {
        points.flatMap { [$0.x + inset, $0.y + inset] }
    }

    /// The box shudders through the stylesheet's keyframes, taken off again once they have played
    /// so the next climb can play them again.
    private static func shudder(_ box: UnsafeMutablePointer<GtkWidget>, for duration: Double) {
        Gtk.removeClass(box, "aura-quake")
        Gtk.addClass(box, "aura-quake")
        let held = Gtk.WeakWidget(box)
        Gtk.after(UInt32(duration * 1000) + 50) {
            guard let box = held.widget else { return }
            Gtk.removeClass(box, "aura-quake")
        }
    }

    /// The window's content knocked down and back on the impact through the stylesheet's keyframes,
    /// which wait for the impact themselves; the run's light is laid over the content, so it stays
    /// on the window's corners while the rest takes the blow.
    private static func knock(_ content: UnsafeMutablePointer<GtkWidget>, _ name: String, until end: Double) {
        Gtk.removeClass(content, name)
        Gtk.addClass(content, name)
        let held = Gtk.WeakWidget(content)
        Gtk.after(UInt32(end * 1000) + 50) {
            guard let content = held.widget else { return }
            Gtk.removeClass(content, name)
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
