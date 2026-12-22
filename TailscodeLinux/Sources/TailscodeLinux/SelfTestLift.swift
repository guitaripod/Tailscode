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
        guard gtk_init_check() != 0 else { return 0 }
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
        gtk_overlay_set_child(op(ground), talk)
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
        gtk_window_destroy(ptr(UnsafeMutableRawPointer(doomed)))
        pump(0.1)
        try expect(
            !TransformationLift.isLifted && TransformationStage.running == 0,
            "and a window closed in the middle of it takes both with it")
        return checks
    }
}
