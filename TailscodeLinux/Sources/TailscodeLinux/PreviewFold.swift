import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Where a Shift+drag over the picture leaves the Duo: the angle it started from, moved by the
/// drag's share of the picture's height — down opens, up closes — and a release within twenty
/// degrees of a pose lands on it.
enum PreviewFold {
    static let poses: [Double] = [0, 90, 180]
    static let snapDistance = 20.0

    static func angle(from start: Double, translation: Double, height: Double) -> Double {
        guard height > 0 else { return clamp(start) }
        return clamp(start + translation / height * 180)
    }

    static func clamp(_ angle: Double) -> Double {
        min(180, max(0, angle))
    }

    static func snapped(_ angle: Double) -> Double {
        let clamped = clamp(angle)
        return poses.first { abs(clamped - $0) <= snapDistance } ?? clamped
    }

    static func reading(_ angle: Double) -> String {
        let degrees = Int(angle.rounded())
        return degrees == 1 ? Localized.text("1 degree") : Localized.text("%@ degrees", String(degrees))
    }

    static var help: String {
        Localized.text("Shift+drag to fold · 1 0° · 2 130° · 3 180° · [ ] step 10° · Esc cancels")
    }
}

/// Sends fold angles no faster than thirty a second: a drag offers one per pointer event, the
/// newest angle is the one that goes, and a finish always sends even when the interval has not
/// passed, so the Mac hears where the hand stopped rather than where it last had to wait.
final class PreviewHingeStream: @unchecked Sendable {
    static let interval: TimeInterval = 1.0 / 30

    private let send: @Sendable (Double) -> Void
    private let schedule: @Sendable (UInt32, @escaping @Sendable () -> Void) -> Void
    private var pending: Double?
    private var sentAt = Date.distantPast
    private var armed = false
    private var generation = 0

    init(
        send: @escaping @Sendable (Double) -> Void,
        schedule: @escaping @Sendable (UInt32, @escaping @Sendable () -> Void) -> Void = {
            Gtk.after($0, $1)
        }
    ) {
        self.send = send
        self.schedule = schedule
    }

    func offer(_ angle: Double, at moment: Date = Date()) {
        pending = angle
        let wait = Self.interval - moment.timeIntervalSince(sentAt)
        guard wait > 0 else {
            generation += 1
            armed = false
            flush(at: moment)
            return
        }
        guard !armed else { return }
        armed = true
        let generation = generation
        schedule(UInt32((wait * 1000).rounded(.up))) { [weak self] in
            guard let self, self.generation == generation else { return }
            self.armed = false
            self.flush()
        }
    }

    func finish(_ angle: Double, at moment: Date = Date()) {
        generation += 1
        armed = false
        pending = angle
        flush(at: moment)
    }

    func cancel() {
        generation += 1
        armed = false
        pending = nil
    }

    private func flush(at moment: Date = Date()) {
        guard let angle = pending else { return }
        pending = nil
        sentAt = moment
        send(angle)
    }
}

extension Gtk {
    /// A primary drag over the picture that folds the Duo only while Shift is held. A drag without
    /// Shift is denied before the touch layer sees it, so the pointer keeps every plain drag.
    static func onShiftDrag(
        _ widget: UnsafeMutablePointer<GtkWidget>,
        begin: @escaping @Sendable (Double, Double) -> Bool,
        update: @escaping @Sendable (Double, Double) -> Void,
        end: @escaping @Sendable (Double, Double) -> Void,
        cancel: @escaping @Sendable () -> Void
    ) {
        _ = releaseInstalled
        let box = Unmanaged.passRetained(
            ShiftDragBox(begin: begin, update: update, end: end, cancel: cancel)
        ).toOpaque()
        tailscode_on_shift_drag(
            widget,
            { x, y, raw in
                guard let raw else { return 0 }
                let box = Unmanaged<ShiftDragBox>.fromOpaque(raw).takeUnretainedValue()
                return box.begin(x, y) ? 1 : 0
            },
            { dx, dy, raw in
                guard let raw else { return }
                Unmanaged<ShiftDragBox>.fromOpaque(raw).takeUnretainedValue().update(dx, dy)
            },
            { dx, dy, raw in
                guard let raw else { return }
                Unmanaged<ShiftDragBox>.fromOpaque(raw).takeUnretainedValue().end(dx, dy)
            },
            { raw in
                guard let raw else { return }
                Unmanaged<ShiftDragBox>.fromOpaque(raw).takeUnretainedValue().cancel()
            }, box)
    }

    final class ShiftDragBox: @unchecked Sendable {
        let begin: @Sendable (Double, Double) -> Bool
        let update: @Sendable (Double, Double) -> Void
        let end: @Sendable (Double, Double) -> Void
        let cancel: @Sendable () -> Void

        init(
            begin: @escaping @Sendable (Double, Double) -> Bool,
            update: @escaping @Sendable (Double, Double) -> Void,
            end: @escaping @Sendable (Double, Double) -> Void,
            cancel: @escaping @Sendable () -> Void
        ) {
            self.begin = begin
            self.update = update
            self.end = end
            self.cancel = cancel
        }
    }
}
