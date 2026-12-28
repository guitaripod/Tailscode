import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// A climb transforms only the face lifted out of the title over the chat, every other face
    /// wearing the new level without a show, in a real window so the bounds are the ones GTK draws:
    /// the double transforms at the display's rate and stops when the show does, the title's face hides while its double is out, the double
    /// springs out of the title past the size it holds and stands over the chat, the level's name is
    /// unseen until the blow, and both are home again once the level has settled; a desk asking for
    /// less lifts nothing and leaves no clock behind.
    static func checkTransformationLift() throws -> Int {
        guard Gtk.hasDisplay else { return 0 }
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("transformation lift: \(label)") }
            checks += 1
        }
        func pump(_ seconds: Double) {
            let until = Date().addingTimeInterval(seconds)
            while Date() < until {
                while g_main_context_iteration(nil, 0) != 0 {}
                usleep(4000)
            }
        }
        func bounds(_ widget: UnsafeMutablePointer<GtkWidget>, in ancestor: UnsafeMutablePointer<GtkWidget>)
            -> (x: Double, y: Double, width: Double, height: Double)
        {
            var box = (x: 0.0, y: 0.0, width: 0.0, height: 0.0)
            _ = tailscode_widget_bounds_in(widget, ancestor, &box.x, &box.y, &box.width, &box.height)
            return box
        }
        let asFound = RepeatingMotion.deskAllows
        defer { tailscode_set_animations_enabled(asFound ? 1 : 0) }
        tailscode_set_animations_enabled(1)
        let clocks = tailscode_live_ticks()
        func crest(_ tier: PowerTier) -> AgentCrest {
            AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, tier: tier)
        }
        let asSet = Power.current.setting
        defer { PowerStore.update { $0 = asSet } }
        PowerStore.update { $0 = .standard }
        guard let climb = Power.current.moment(from: .one, to: .two) else {
            throw SelfTestFailure("transformation lift: no climb to play")
        }

        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(UnsafeMutableRawPointer(window)), 900, 700)
        let overlay = gtk_overlay_new()!
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        let title = AgentsFace(size: .header)
        let pane = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_vexpand(pane, 1)
        gtk_box_append(ptr(column), title.widget)
        gtk_box_append(ptr(column), pane)
        gtk_overlay_set_child(op(overlay), column)
        gtk_window_set_child(ptr(UnsafeMutableRawPointer(window)), overlay)
        defer { gtk_window_destroy(ptr(UnsafeMutableRawPointer(window))) }
        gtk_window_present(ptr(UnsafeMutableRawPointer(window)))
        title.show(crest(.one), icon: nil, settled: false, seed: "lift", finishedAt: nil)
        pump(0.6)

        title.show(crest(.two), icon: nil, settled: false, seed: "lift", finishedAt: nil)
        try expect(!title.evolving, "a face that is not lifted wears the climb without transforming")
        let home = bounds(title.widget, in: overlay)
        TransformationLift.play(
            TransformationLift.Face(
                view: title, before: crest(.one), after: crest(.two), icon: nil, seed: "lift", pane: pane),
            move: climb, over: overlay)
        guard let lifted = TransformationLift.liftedFace else {
            throw SelfTestFailure("transformation lift: a climb lifts no face out of the title")
        }
        try expect(gtk_widget_get_opacity(title.widget) == 0, "the title's own face hides while its double is out")
        try expect(lifted.evolving, "the double transforms from the level the title wore into the one it climbed to")
        let glass = gtk_widget_get_parent(lifted.widget).flatMap { gtk_widget_get_parent($0) }
        try expect(
            glass.map { gtk_widget_get_can_target($0) == 0 && gtk_widget_get_parent($0) == overlay } == true,
            "it stands on glass over the window that never takes a click")
        pump(0.1)
        let rising = bounds(lifted.widget, in: overlay)
        try expect(
            rising.y + rising.height / 2 > home.y + home.height / 2 + 20 && rising.width > home.width * 2,
            "springing out of the title, already many times its size")
        pump(0.5)
        let standing = bounds(lifted.widget, in: overlay)
        let chat = bounds(pane, in: overlay)
        try expect(
            abs(standing.width - AgentsFace.Size.stage(FaceLift.side(width: chat.width, height: chat.height)).whole) < 1
                && abs(standing.x + standing.width / 2 - (chat.x + chat.width / 2)) < 2,
            "standing at its full size over the middle of the chat")
        pump(climb.duration)
        try expect(
            !TransformationLift.isLifted && gtk_widget_get_opacity(title.widget) == 1 && !title.evolving,
            "and home again, the title's face back and its own show over, once the level has settled")

        tailscode_set_animations_enabled(0)
        let stage = AgentsFace(size: .header)
        stage.show(crest(.one), icon: nil, settled: false, seed: "still", finishedAt: nil)
        stage.show(crest(.five), icon: nil, settled: false, seed: "still", finishedAt: nil)
        try expect(!stage.evolving, "a desk asking for less shows the new level without the show")
        TransformationLift.play(
            TransformationLift.Face(
                view: title, before: crest(.two), after: crest(.four), icon: nil, seed: "lift", pane: pane),
            move: Power.current.moment(from: .two, to: .four) ?? climb, over: overlay)
        try expect(
            !TransformationLift.isLifted && gtk_widget_get_opacity(title.widget) == 1,
            "and lifts nothing out of the title")
        pump(0.1)
        try expect(tailscode_live_ticks() <= clocks + 1, "and leaves no clock of its own behind")

        tailscode_set_animations_enabled(1)
        guard let highest = Power.current.moment(from: .rest, to: .top) else {
            throw SelfTestFailure("transformation lift: no climb to the top")
        }
        let doomed = gtk_window_new()!
        gtk_window_set_default_size(ptr(UnsafeMutableRawPointer(doomed)), 900, 700)
        let ground = gtk_overlay_new()!
        let face = AgentsFace(size: .header)
        let talk = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(talk), face.widget)
        gtk_overlay_set_child(op(ground), WindowSway.hold(talk))
        gtk_window_set_child(ptr(UnsafeMutableRawPointer(doomed)), ground)
        gtk_window_present(ptr(UnsafeMutableRawPointer(doomed)))
        face.show(crest(.rest), icon: nil, settled: false, seed: "doomed", finishedAt: nil)
        pump(0.4)
        TransformationStage.play(
            highest, from: talk, aura: AuraPainter(),
            lift: TransformationLift.Face(
                view: face, before: crest(.rest), after: crest(.top), icon: nil, seed: "doomed", pane: talk),
            on: TransformationStage.Surface(overlay: ground, corners: 0))
        pump(0.2)
        try expect(
            TransformationLift.isLifted && TransformationStage.running == 1, "a send lifts a face and races the window's edge")
        try expect(WindowSway.running == 1, "with a blow for the window to take")
        let screen = 900.0 * 700
        var dearest = -1.0
        for _ in 0..<12 {
            pump(0.07)
            var layer = gtk_widget_get_first_child(ground)
            while let next = layer {
                if String(cString: g_type_name_from_instance(ptr(next))) == "TailscodeEdgeRun" {
                    dearest = max(dearest, tailscode_widget_painted_area(next))
                }
                layer = gtk_widget_get_next_sibling(next)
            }
        }
        try expect(
            dearest >= 0 && dearest < screen * 0.05,
            "the light round the window is drawn by the GPU and never painted window-sized: \(Int(dearest)) square points")
        gtk_window_destroy(ptr(UnsafeMutableRawPointer(doomed)))
        pump(0.1)
        try expect(
            !TransformationLift.isLifted && TransformationStage.running == 0 && WindowSway.running == 0,
            "and a window closed in the middle of it takes all of it along")
        return checks + (try checkArrival())
    }

    /// A chat that begins calls its agent up to the middle of the empty page and home, by a way that is
    /// never the one before: out of a title still waiting to be laid out, larger than a later climb's,
    /// at rest as at any level, landing where the title's face is by then and never twice over.
    private static func checkArrival() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("new chat's arrival: \(label)") }
            checks += 1
        }
        func pump(until done: () -> Bool = { false }, _ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end, !done() {
                while g_main_context_iteration(nil, 0) != 0 {}
                usleep(4000)
            }
        }
        func middle(_ widget: UnsafeMutablePointer<GtkWidget>, in ancestor: UnsafeMutablePointer<GtkWidget>)
            -> (x: Double, y: Double, width: Double)
        {
            var box = (x: 0.0, y: 0.0, width: 0.0, height: 0.0)
            _ = tailscode_widget_bounds_in(widget, ancestor, &box.x, &box.y, &box.width, &box.height)
            return (box.x + box.width / 2, box.y + box.height / 2, box.width)
        }
        func crest(_ tier: PowerTier) -> AgentCrest {
            AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, tier: tier)
        }
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(UnsafeMutableRawPointer(window)), 900, 700)
        let overlay = gtk_overlay_new()!
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        let title = AgentsFace(size: .header)
        gtk_widget_set_halign(title.widget, GTK_ALIGN_CENTER)
        let pane = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_vexpand(pane, 1)
        let page = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_vexpand(page, 1)
        let box = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_size_request(box, 300, 90)
        gtk_box_append(ptr(pane), page)
        gtk_box_append(ptr(pane), box)
        gtk_box_append(ptr(column), title.widget)
        gtk_box_append(ptr(column), pane)
        gtk_overlay_set_child(op(overlay), column)
        gtk_window_set_child(ptr(UnsafeMutableRawPointer(window)), overlay)
        defer { gtk_window_destroy(ptr(UnsafeMutableRawPointer(window))) }
        title.show(crest(.rest), icon: nil, settled: false, seed: "arrival", finishedAt: nil)
        gtk_window_present(ptr(UnsafeMutableRawPointer(window)))

        func arrive(at tier: PowerTier, calledUp: Bool) throws -> FaceJourney {
            guard let move = Power.current.arrival(at: tier) else {
                throw SelfTestFailure("new chat's arrival: nothing to play at \(tier)")
            }
            TransformationLift.play(
                TransformationLift.Face(
                    view: title, before: crest(.rest), after: crest(tier), icon: nil, seed: "arrival", pane: pane, box: box,
                    begins: true, calledUp: calledUp),
                move: move, over: overlay)
            pump(until: { TransformationLift.isLifted }, 1)
            guard let journey = TransformationLift.journey, let lifted = TransformationLift.liftedFace else {
                throw SelfTestFailure("new chat's arrival: no face is called up")
            }
            pump(0.5)
            let standing = middle(lifted.widget, in: overlay), chat = middle(pane, in: overlay), foot = middle(box, in: overlay)
            let head = middle(title.widget, in: overlay)
            try expect(
                abs(standing.x - chat.x) < 2 && standing.y > head.y + standing.width / 2 && standing.y < foot.y - standing.width / 2,
                "it stands on the empty page, clear of the title and the box")
            return journey
        }

        let first = try arrive(at: .rest, calledUp: true)
        let foot = middle(box, in: overlay)
        try expect(
            first.flight.route != .straight && abs(first.from.y - foot.y) < 1 && first.stand.y > first.home.y + first.stand.side,
            "a chat at rest is seen in too, out of the box, and flies home rather than dropping back")
        gtk_widget_set_margin_start(title.widget, 160)
        pump(until: { !TransformationLift.isLifted }, first.endsAt + 0.5)
        try expect(
            !TransformationLift.isLifted && gtk_widget_get_opacity(title.widget) == 1, "and it is home, the title's face back")

        let second = try arrive(at: .two, calledUp: false)
        let moved = middle(title.widget, in: overlay)
        try expect(
            second.flight.route != first.flight.route && second.flight.route != .straight,
            "the next one flies home another way")
        try expect(
            abs(second.from.x - moved.x) < 1 && abs(second.home.x - first.home.x) > 40
                && second.stand.side > AgentsFace.Size.stage(FaceLift.side(width: 900, height: 700)).whole,
            "out of the title it was already seen in, and larger than a later climb's")
        gtk_widget_set_margin_start(title.widget, 0)
        pump(until: { TransformationLift.journey.map { $0.home != second.home } ?? true }, second.endsAt)
        let landing = middle(title.widget, in: overlay)
        try expect(
            TransformationLift.journey.map { abs($0.home.x - landing.x) < 1 } == true,
            "a title that moves while its agent is out is where it lands")
        pump(until: { !TransformationLift.isLifted }, second.endsAt)
        try expect(!TransformationLift.isLifted && gtk_widget_get_opacity(title.widget) == 1, "and home again")
        return checks
    }
}
