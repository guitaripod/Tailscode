import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The agent lifted out of the window's title while it transforms, as on the phone and the Mac: a
/// face a few times the title's springs out to stand over the focused chat, powers up through the
/// whole show there with its new form's name called out on the blow, and flies back into the
/// title as the form settles, along `FaceLift`'s curves. The title's own face hides meanwhile, and
/// nothing here takes a click, so typing carries on underneath. A climb while one is out sends it
/// home at once and lifts the next.
final class TransformationLift: @unchecked Sendable {
    /// Who is lifted and from where: the title's face, the crest it wore before the climb and the
    /// one it climbed to, what it is doing, the conversation that keeps its motion its own, and
    /// the chat it powers up over.
    struct Face {
        let view: AgentsFace
        let before: AgentCrest
        let after: AgentCrest
        let icon: ActivityIcon?
        let seed: String
        let pane: UnsafeMutablePointer<GtkWidget>
    }

    /// The face out now, which keeps itself until it lands; only the GTK thread lifts or lands one.
    private nonisolated(unsafe) static var current: TransformationLift?

    /// Whether a face is out of its title now, for the harness.
    static var isLifted: Bool { current != nil }

    /// The face out of its title now, for the harness.
    static var liftedFace: AgentsFace? { current?.lifted }

    private let overlay: UnsafeMutablePointer<GtkWidget>
    private let glass = gtk_fixed_new()!
    private let stage = gtk_fixed_new()!
    private let lifted: AgentsFace
    private let name: UnsafeMutablePointer<GtkWidget>?
    private let source: Gtk.WeakWidget
    private let move: PowerMoment
    private let size: AgentsFace.Size
    private let home: (x: Double, y: Double)
    private let spot: (x: Double, y: Double)
    private let shrunk: Double
    private var nameSize = (width: 0.0, height: 0.0)
    private var start = 0.0
    private var landed = false
    private lazy var clock = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    static func play(_ face: Face, move: PowerMoment, over overlay: UnsafeMutablePointer<GtkWidget>) {
        current?.land()
        guard gtk_widget_is_visible(face.view.widget) != 0, gtk_widget_get_mapped(face.view.widget) != 0 else { return }
        var from = (x: 0.0, y: 0.0, width: 0.0, height: 0.0)
        var area = (x: 0.0, y: 0.0, width: 0.0, height: 0.0)
        guard
            tailscode_widget_bounds_in(face.view.widget, overlay, &from.x, &from.y, &from.width, &from.height) != 0,
            tailscode_widget_bounds_in(face.pane, overlay, &area.x, &area.y, &area.width, &area.height) != 0,
            from.width > 0, area.width > 0
        else { return }
        let lift = TransformationLift(face, move: move, from: from, area: area, over: overlay)
        current = lift
        lift.begin(face)
    }

    private init(
        _ face: Face, move: PowerMoment, from: (x: Double, y: Double, width: Double, height: Double),
        area: (x: Double, y: Double, width: Double, height: Double), over overlay: UnsafeMutablePointer<GtkWidget>
    ) {
        self.overlay = overlay
        self.move = move
        size = .stage(FaceLift.side(width: area.width, height: area.height))
        lifted = AgentsFace(size: size)
        source = Gtk.WeakWidget(face.view.widget)
        home = (from.x + from.width / 2, from.y + from.height / 2)
        shrunk = from.width / size.whole
        spot = (
            area.x + area.width / 2,
            min(max(from.y + from.height, area.y) + 24 + size.whole * (0.5 + FaceLift.margin / 2), area.y + area.height / 2)
        )
        name = Power.current.title(move.tier).map { title in
            let label = Gtk.label(title, css: "form-name", selectable: false)
            Gtk.addClass(label, PowerStylesheet.nameClass(move.tier))
            return label
        }
    }

    private func begin(_ face: Face) {
        g_object_ref(UnsafeMutableRawPointer(overlay))
        for layer in [glass, stage] {
            gtk_widget_set_can_target(layer, 0)
            gtk_widget_set_overflow(layer, GTK_OVERFLOW_VISIBLE)
        }
        gtk_fixed_put(ptr(glass), stage, 0, 0)
        gtk_fixed_put(ptr(stage), lifted.widget, 0, 0)
        if let name {
            gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_NONE)
            tailscode_set_accessible_hidden(name, 1)
            gtk_fixed_put(ptr(stage), name, 0, 0)
            var minimum: Int32 = 0, natural: Int32 = 0, ignoredA: Int32 = 0, ignoredB: Int32 = 0
            gtk_widget_measure(name, GTK_ORIENTATION_HORIZONTAL, -1, &minimum, &natural, &ignoredA, &ignoredB)
            nameSize.width = Double(natural)
            gtk_widget_measure(name, GTK_ORIENTATION_VERTICAL, natural, &minimum, &natural, &ignoredA, &ignoredB)
            nameSize.height = Double(natural)
        }
        lifted.pace = TransformationStage.pace
        lifted.show(face.before, icon: face.icon, settled: false, seed: face.seed, finishedAt: nil)
        gtk_overlay_add_overlay(op(overlay), glass)
        Gtk.whenGone(glass) { [weak self] in self?.land() }
        lifted.show(face.after, icon: face.icon, settled: false, seed: face.seed, finishedAt: nil)
        gtk_widget_set_opacity(face.view.widget, 0)
        start = Self.now
        place(at: 0)
        guard clock.lay(on: glass, meaning: .working) else { return land() }
    }

    private func land() {
        guard !landed else { return }
        landed = true
        Gtk.take(glass, off: overlay)
        clock.lift()
        g_object_unref(UnsafeMutableRawPointer(overlay))
        if let face = source.widget { gtk_widget_set_opacity(face, 1) }
        if Self.current === self { Self.current = nil }
    }

    private func step() {
        let time = (Self.now - start) * TransformationStage.pace
        guard time < move.duration else { return land() }
        place(at: time)
    }

    /// Stands the face where its flight has it `time` seconds in, scaled about its middle, and the
    /// form's name under it as the shout has it then.
    private func place(at time: Double) {
        let whole = size.whole
        let flight = FaceLift.flight(at: time, duration: move.duration, shrunk: shrunk)
        let x = home.x + (spot.x - home.x) * flight.share
        let y = home.y + (spot.y - home.y) * flight.share
        tailscode_fixed_place_scaled(
            glass, stage, x - flight.scale * whole / 2, y - flight.scale * whole / 2, flight.scale)
        guard let name else { return }
        let shout = FaceLift.shout(at: time, move: move)
        let middle = (x: whole / 2, y: whole * (1 - FaceLift.margin / 4) + nameSize.height / 2)
        tailscode_fixed_place_scaled(
            stage, name, middle.x - shout.scale * nameSize.width / 2, middle.y - shout.scale * nameSize.height / 2,
            shout.scale)
        gtk_widget_set_opacity(name, shout.alpha)
    }
}
