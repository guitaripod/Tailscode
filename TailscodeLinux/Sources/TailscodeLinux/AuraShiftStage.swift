import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The prompt box's answer to a picked level (`PowerShift`): light racing round the ring, the box
/// breathing or shuddering under it and its marks thrown as it lands, while the window around it
/// takes what the level is strong enough to throw at it (`TransformationStage.play(_:from:)`). The
/// run is `edgerun.c` over the box's overlay; the breath and the shudder are keyframes sampled from
/// Core (`PowerStylesheet`). Each pick ends the one before. It lives on the GTK thread like the editor that
/// holds it, which is what its unchecked sendability vouches for: `Gtk.after` hands it back on that
/// thread.
final class AuraShiftStage: @unchecked Sendable {
    private var run: TransformationStage?
    private var round: TransformationStage?
    private var worn: String?
    /// What takes the rest of a pick when it is not the box's own window.
    var surface: TransformationStage.Surface?

    func answer(
        _ shift: PowerShift, from old: PowerTier, box: UnsafeMutablePointer<GtkWidget>, aura: AuraPainter
    ) {
        AppLog.write(.ui, "aura shift \(shift.way) to \(shift.tier)")
        PowerStylesheet.settle()
        run?.end()
        run = nil
        round?.end()
        round = shift.strikes ? TransformationStage.play(shift, from: old, box: box, on: surface) : nil
        guard RepeatingMotion.deskAllows else {
            if shift.bursts { aura.flare(after: 0) }
            return
        }
        if let edge = shift.run {
            if shift.way == .up { aura.hold(old, for: shift.meets) }
            let course = TransformationStage.Course(
                origin: shift.origin, startsAt: 0, lasts: shift.duration, radius: 0, inset: edge.line / 2 + 0.5)
            run = TransformationStage.race(edge, course: course, over: box)
        }
        if shift.bursts { aura.flare(after: shift.swellAt) }
        if let worn { Gtk.removeClass(box, worn) }
        worn = nil
        guard shift.swell.peak != 1 || shift.quake != nil else { return }
        let name = PowerStylesheet.shiftClass(from: old, to: shift.tier)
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
