import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The window taking a blow (`PowerMoment.Jolt`): what stands under an overlay thrown and settling,
/// read from Core on every tick of its own frame clock and drawn where it stands (sway.c). The run's
/// light is laid over the content and not in it, so it stays on the window's corners while the rest
/// takes the blow. A blow that lands while another is still settling takes its place.
final class WindowSway: @unchecked Sendable {
    private let sway: UnsafeMutablePointer<GtkWidget>
    private let jolt: PowerMoment.Jolt
    private let lands: Double
    private lazy var clock = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }
    private nonisolated(unsafe) static var swaying: [Int: WindowSway] = [:]

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// How many are settling now, for the harness.
    static var running: Int { swaying.count }

    /// `content` as an overlay's child that can take a blow. A window closed in the middle of one stops
    /// its clock, so the blow is ended for it.
    static func hold(_ content: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        let sway = tailscode_sway_new(content)!
        let key = Int(bitPattern: sway)
        Gtk.whenGone(sway) { swaying[key]?.settle() }
        return sway
    }

    /// Whether what `overlay` lies over can.
    static func isHeld(in overlay: UnsafeMutablePointer<GtkWidget>) -> Bool {
        tailscode_is_sway(gtk_overlay_get_child(op(overlay))) != 0
    }

    /// Throws what `overlay` lies over by `jolt`, `delay` seconds from now.
    static func throwContent(
        of overlay: UnsafeMutablePointer<GtkWidget>, by jolt: PowerMoment.Jolt, after delay: Double
    ) {
        guard isHeld(in: overlay), let sway = gtk_overlay_get_child(op(overlay)) else { return }
        swaying[Int(bitPattern: sway)]?.settle()
        let thrown = WindowSway(sway, jolt: jolt, lands: now + delay / TransformationStage.pace)
        guard thrown.clock.lay(on: sway, meaning: .working) else { return }
        swaying[Int(bitPattern: sway)] = thrown
    }

    private init(_ sway: UnsafeMutablePointer<GtkWidget>, jolt: PowerMoment.Jolt, lands: Double) {
        self.sway = sway
        self.jolt = jolt
        self.lands = lands
    }

    private func step() {
        let since = (Self.now - lands) * TransformationStage.pace
        guard since < jolt.duration else { return settle() }
        tailscode_sway_set(sway, jolt.offset(since: since))
    }

    private func settle() {
        let key = Int(bitPattern: sway)
        guard Self.swaying[key] === self else { return }
        tailscode_sway_set(sway, 0)
        Self.swaying[key] = nil
        clock.lift()
    }
}
