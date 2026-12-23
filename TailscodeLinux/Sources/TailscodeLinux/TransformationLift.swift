import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The agent lifted out of the window's title while it transforms, as on the phone and the Mac: a
/// face a few times the title's springs out to stand over the focused chat, powers up through the
/// whole show there with its new form's name called out on the blow, and flies back into the
/// title as the form settles. A chat that begins calls its agent up in its base form to the middle of
/// the empty page, and it flies home from there by a way of its own. Where it stands at every moment is
/// Core's (`FaceJourney`), and so is the light it throws on the page (`FaceWake`). The title's own face
/// hides meanwhile, and nothing here takes a click, so typing carries on underneath. A climb while one
/// is out sends it home at once and lifts the next.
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
        /// The message box, which the face stands clear of.
        var box: UnsafeMutablePointer<GtkWidget>?
        /// Whether the chat begins with this message.
        var begins = false
        /// Whether the chat came into the window with the message, so that its agent rises out of the
        /// box rather than out of a title nobody has seen it in.
        var calledUp = false
    }

    /// The face out now, which keeps itself until it lands; only the GTK thread lifts or lands one.
    private nonisolated(unsafe) static var current: TransformationLift?

    /// Whether a face is out of its title now, for the harness.
    static var isLifted: Bool { current != nil }

    /// The face out of its title now, for the harness.
    static var liftedFace: AgentsFace? { current?.lifted }

    /// The journey it is on, for the harness.
    static var journey: FaceJourney? { current?.journey }

    private let overlay: UnsafeMutablePointer<GtkWidget>
    private let glass = gtk_fixed_new()!
    private let stage = gtk_fixed_new()!
    private let light = PaintLayer()
    private let lifted: AgentsFace
    private let name: UnsafeMutablePointer<GtkWidget>?
    private let source: Gtk.WeakWidget
    private let size: AgentsFace.Size
    private let dark: Bool
    private var journey: FaceJourney
    private var wake: FaceWake
    private var time = 0.0
    private var nameSize = (width: 0.0, height: 0.0)
    private var start = 0.0
    private var landed = false
    private lazy var clock = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// Lifts `face` over `overlay`. A title that only just took the chat has not been laid out yet, and
    /// its agent sets out a frame or two later, when it has.
    static func play(
        _ face: Face, move: PowerMoment, over overlay: UnsafeMutablePointer<GtkWidget>, tries: Int = 12
    ) {
        current?.land()
        guard gtk_widget_get_visible(face.view.widget) != 0 else { return }
        guard gtk_widget_get_mapped(face.view.widget) != 0, let title = area(face.view.widget, in: overlay),
            let pane = area(face.pane, in: overlay)
        else {
            guard tries > 0, gtk_widget_get_root(face.view.widget) != nil else { return }
            let held = Gtk.WeakWidget(overlay)
            nonisolated(unsafe) let waiting = face
            Gtk.after(16) {
                guard current == nil, let overlay = held.widget else { return }
                play(waiting, move: move, over: overlay, tries: tries - 1)
            }
            return
        }
        let lift = TransformationLift(face, move: move, title: title, pane: pane, over: overlay)
        current = lift
        lift.begin(face)
    }

    private static func area(
        _ widget: UnsafeMutablePointer<GtkWidget>, in overlay: UnsafeMutablePointer<GtkWidget>
    ) -> FaceJourney.Area? {
        var area = FaceJourney.Area(x: 0, y: 0, width: 0, height: 0)
        guard tailscode_widget_bounds_in(widget, overlay, &area.x, &area.y, &area.width, &area.height) != 0, area.width > 0
        else { return nil }
        return area
    }

    private init(
        _ face: Face, move: PowerMoment, title: FaceJourney.Area, pane: FaceJourney.Area,
        over overlay: UnsafeMutablePointer<GtkWidget>
    ) {
        self.overlay = overlay
        size = .stage(FaceLift.side(width: pane.width, height: pane.height, begins: face.begins))
        lifted = AgentsFace(size: size)
        source = Gtk.WeakWidget(face.view.widget)
        dark = MatrixTheme.palette.isDark
        journey = FaceJourney(
            move, begins: face.begins, whole: size.whole, title: title, pane: pane,
            box: face.box.flatMap { Self.area($0, in: overlay) }, calledUp: face.calledUp, seed: face.seed)
        wake = FaceWake(journey, dark: dark)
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
        gtk_widget_set_can_target(light.widget, 0)
        gtk_widget_set_size_request(light.widget, gtk_widget_get_width(overlay), gtk_widget_get_height(overlay))
        light.draw = { [weak self] snapshot, _, _ in self?.shine(snapshot) }
        gtk_fixed_put(ptr(glass), light.widget, 0, 0)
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
        AppLog.write(.ui, "lifted: begins=\(face.begins) called=\(face.calledUp) flight=\(journey.flight.route)")
        start = Self.now
        place()
        guard clock.lay(on: glass, meaning: .working) else { return land() }
    }

    private func land() {
        guard !landed else { return }
        landed = true
        light.draw = nil
        Gtk.take(glass, off: overlay)
        clock.lift()
        g_object_unref(UnsafeMutableRawPointer(overlay))
        if let face = source.widget { gtk_widget_set_opacity(face, 1) }
        if Self.current === self { Self.current = nil }
    }

    private func step() {
        time = (Self.now - start) * TransformationStage.pace
        guard time < journey.endsAt else { return land() }
        if time >= journey.leavesAt { follow() }
        place()
        light.redraw()
    }

    /// Ends the flight where the title's face is now: a chat given its name moves it.
    private func follow() {
        guard let face = source.widget, let title = Self.area(face, in: overlay) else { return }
        let home = FaceJourney.Place(x: title.x + title.width / 2, y: title.y + title.height / 2, side: title.width)
        guard home != journey.home else { return }
        journey.lands(at: home)
        wake = FaceWake(journey, dark: dark)
    }

    private func shine(_ snapshot: PaintSnapshot) {
        for flash in wake.flashes where time >= flash.starts && time <= flash.ends { snapshot.glow(flash.glow(at: time)) }
        for part in wake.parts where time >= part.starts && time <= part.ends { snapshot.light(part.light(at: time)) }
    }

    /// Stands the face where its journey has it now, and the form's name under it as the shout has it.
    private func place() {
        let whole = size.whole, stance = journey.stance(at: time)
        tailscode_fixed_place_mapped(
            glass, stage, stance.x, stance.y, stance.a, stance.b, stance.c, stance.d, whole / 2, whole / 2)
        gtk_widget_set_opacity(stage, stance.alpha)
        guard let name else { return }
        let shout = FaceLift.shout(at: time, move: journey.move, flight: journey.landsAt - journey.leavesAt)
        let middle = (x: whole / 2, y: whole * (1 - FaceLift.margin / 4) + nameSize.height / 2)
        tailscode_fixed_place_scaled(
            stage, name, middle.x - shout.scale * nameSize.width / 2, middle.y - shout.scale * nameSize.height / 2,
            shout.scale)
        gtk_widget_set_opacity(name, shout.alpha)
    }
}
