import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The sound of a level as bars, dim, lit in the level's own light up to where it has played, with
/// the blow marked. It plays nothing itself: it is told when a sound begins and follows it.
final class PowerWave: @unchecked Sendable {
    let widget = gtk_drawing_area_new()!
    private var tier: PowerTier
    private var playing: (since: Double, from: Double)?
    private lazy var clock = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }

    init(tier: PowerTier) {
        self.tier = tier
        gtk_drawing_area_set_content_height(ptr(widget), 40)
        gtk_widget_set_hexpand(widget, 1)
        tailscode_set_accessible_hidden(widget, 1)
        installDraw()
    }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    func show(_ tier: PowerTier) {
        guard tier != self.tier else { return }
        self.tier = tier
        stop()
    }

    /// Makes the clip that is drawn, off the GTK thread, and draws it once it is there.
    func load() {
        let cue = Power.current.sounded(tier), held = Gtk.WeakWidget(widget)
        guard PowerSoundBank.shared.ready(cue) == nil else { return redraw() }
        DispatchQueue.global(qos: .userInitiated).async {
            _ = PowerSoundBank.shared.clip(cue)
            Gtk.onMain { if let widget = held.widget { gtk_widget_queue_draw(widget) } }
        }
    }

    /// Follows a sound that has just begun `start` seconds in.
    func follow(from start: Double) {
        playing = (Self.now, start)
        redraw()
        clock.lay(on: widget, meaning: .working)
    }

    func stop() {
        playing = nil
        clock.lift()
        redraw()
    }

    func redraw() { gtk_widget_queue_draw(widget) }

    private var clip: PowerClip? { PowerSoundBank.shared.ready(Power.current.sounded(tier)) }

    /// Where the playhead is in the clip, or nil once the clip has played out.
    private var head: Double? {
        guard let playing else { return nil }
        let at = playing.from + Self.now - playing.since
        return at < clip?.duration ?? 6 ? at : nil
    }

    private func step() {
        if head == nil { return stop() }
        redraw()
    }

    private func installDraw() {
        _ = Gtk.releaseInstalled
        let box = Unmanaged.passRetained(Hold(self)).toOpaque()
        gtk_drawing_area_set_draw_func(
            ptr(widget),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                Unmanaged<Hold>.fromOpaque(raw).takeUnretainedValue().wave?.paint(
                    cr, width: Double(width), height: Double(height))
            }, box,
            { raw in
                guard let raw else { return }
                Unmanaged<Hold>.fromOpaque(raw).release()
            })
    }

    /// Handed to GTK's draw callback, which runs only on the GTK thread that made it, and holds the
    /// wave weakly so a closed page is never drawn.
    private final class Hold: @unchecked Sendable {
        weak var wave: PowerWave?
        init(_ wave: PowerWave) { self.wave = wave }
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        guard let clip, width > 0 else { return }
        var ink = GdkRGBA()
        gtk_widget_get_color(widget, &ink)
        let glow = Power.current.wear(.sound).style.tint(tier, dark: MatrixTheme.palette.isDark)
        let bar = 3.0, gap = 2.0
        let peaks = clip.peaks(max(1, Int((width + gap) / (bar + gap))))
        let head = self.head.map { width * $0 / clip.duration } ?? -1
        for (index, peak) in peaks.enumerated() {
            let x = Double(index) * (bar + gap)
            let tall = max(bar, pow(peak, 0.7) * height)
            if x <= head {
                cairo_set_source_rgba(cr, glow.red, glow.green, glow.blue, 1)
            } else {
                cairo_set_source_rgba(cr, Double(ink.red), Double(ink.green), Double(ink.blue), 0.25)
            }
            cairo_rectangle(cr, x, (height - tall) / 2, bar, tall)
            cairo_fill(cr)
        }
        cairo_set_source_rgba(cr, glow.red, glow.green, glow.blue, 0.55)
        cairo_rectangle(cr, width * clip.impact / clip.duration - 1, 0, 2, height)
        cairo_fill(cr)
    }
}
