import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The prompt box's answer to a picked level (`AuraShift`): streaks of the new form's metal racing
/// round the ring on a climb and slamming together at the top as its bolts crack, the old form's
/// light draining down both sides on a fall, and the box breathing in or out under it, shuddering
/// on the way up to the third form, while the window around it takes what the form is strong enough
/// to throw at it (`TransformationStage.play(_:from:)`). The run is `edgerun.c` over the box's overlay; the breath and
/// the shudder are the stylesheet's keyframes sampled from Core (`MatrixStylesheet.shiftRules`).
/// Each pick ends the one before. It lives on the GTK thread like the editor that holds it, which
/// is what its unchecked sendability vouches for: `Gtk.after` hands it back on that thread.
final class AuraShiftStage: @unchecked Sendable {
    private var run: TransformationStage?
    private var round: TransformationStage?
    private var worn: String?

    func answer(
        _ shift: AuraShift, from old: AuraForm, box: UnsafeMutablePointer<GtkWidget>, aura: AuraPainter
    ) {
        AppLog.write(.ui, "aura shift \(shift.way) to \(shift.form)")
        run?.end()
        run = nil
        round?.end()
        round = shift.strikes ? TransformationStage.play(shift, from: box) : nil
        guard RepeatingMotion.deskAllows else {
            if shift.bursts { aura.flare(after: 0) }
            return
        }
        if shift.way == .up { aura.hold(old, for: shift.meets) }
        if let edge = shift.run {
            let course = TransformationStage.Course(
                origin: shift.origin, startsAt: 0, lasts: shift.duration, radius: 0, inset: edge.line / 2 + 0.5)
            run = TransformationStage.race(edge, course: course, over: box)
        }
        if shift.bursts { aura.flare(after: shift.swellAt) }
        if let worn { Gtk.removeClass(box, worn) }
        let name = MatrixStylesheet.shiftClass(shift)
        Gtk.addClass(box, name)
        worn = name
        let held = Gtk.WeakWidget(box)
        Gtk.after(UInt32(shift.duration * 1000) + 50) { [weak self] in
            guard let self, self.worn == name else { return }
            self.worn = nil
            if let box = held.widget { Gtk.removeClass(box, name) }
        }
    }
}
