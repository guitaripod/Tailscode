import Foundation
import TailscodeCore

/// Times a picture's way off the clipboard for the `pastepicture` drive verb: how long until the
/// composer would hold it, and the longest the main loop went without a turn meanwhile, which is
/// the freeze a person feels as a paste that takes a moment to show.
final class PasteProbe: @unchecked Sendable {
    private let clock = ContinuousClock()
    private let start: ContinuousClock.Instant
    private var lastTick: ContinuousClock.Instant
    private var longestGap: Duration = .zero
    private var landed = false

    private init() {
        start = clock.now
        lastTick = start
    }

    static func run() {
        let probe = PasteProbe()
        probe.tick()
        Gtk.readClipboard { offer in
            Gtk.onMain { probe.land(offer) }
        }
    }

    private func tick() {
        let now = clock.now
        longestGap = max(longestGap, now - lastTick)
        lastTick = now
        guard !landed else { return }
        Gtk.after(2) { [self] in tick() }
    }

    private func land(_ offer: ClipboardOffer) {
        tick()
        landed = true
        let image = offer.images.first
        let line = String(
            format: "PASTEPICTURE ms=%.1f stall=%.1f mime=%@ bytes=%d\n",
            Self.milliseconds(clock.now - start), Self.milliseconds(longestGap),
            image?.mime ?? "none", image?.data.count ?? 0)
        FileHandle.standardOutput.write(Data(line.utf8))
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000
            + Double(duration.components.attoseconds) / 1e15
    }
}
