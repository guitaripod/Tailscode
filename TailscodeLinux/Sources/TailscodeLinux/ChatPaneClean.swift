import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension ChatPane {
    /// Clean moved for one reply or for all of them. A model's version can land several times a
    /// second across chats, so the rebuild waits for the main loop and is made once.
    func cleanChanged() {
        guard !cleanRebuildPending else { return }
        cleanRebuildPending = true
        Gtk.onMain { [weak self] in
            guard let self else { return }
            self.cleanRebuildPending = false
            guard let state = self.lastState else { return }
            if self.lease != nil {
                self.feed.rebuild(state)
            } else if !self.isParked {
                self.apply(state: state, rows: self.paneRows(for: state))
            }
        }
    }

    /// A pinch on the touchpad or the screen over the transcript reads this chat one stop shorter
    /// (in) or fuller (out), once per gesture, as the same pinch does on the phone and the Mac.
    func installCleanPinch(on widget: UnsafeMutablePointer<GtkWidget>) {
        guard let zoom = gtk_gesture_zoom_new() else { return }
        gtk_widget_add_controller(widget, zoom)
        let box = Unmanaged.passRetained(CleanPinchBox { [weak self] phase, scale in
            Gtk.onMain { [weak self] in self?.cleanPinched(phase, scale: scale) }
        }).toOpaque()
        let changed: @convention(c) (OpaquePointer?, Double, UnsafeMutableRawPointer?) -> Void = { _, scale, raw in
            guard let raw else { return }
            Unmanaged<CleanPinchBox>.fromOpaque(raw).takeUnretainedValue().handle(.changed, scale)
        }
        let ended: @convention(c) (OpaquePointer?, OpaquePointer?, UnsafeMutableRawPointer?) -> Void = { _, _, raw in
            guard let raw else { return }
            Unmanaged<CleanPinchBox>.fromOpaque(raw).takeUnretainedValue().handle(.ended, 0)
        }
        tailscode_connect(
            UnsafeMutableRawPointer(zoom), "scale-changed", unsafeBitCast(changed, to: GCallback.self), box)
        tailscode_connect(UnsafeMutableRawPointer(zoom), "end", unsafeBitCast(ended, to: GCallback.self), box)
    }

    private func cleanPinched(_ phase: CleanPinchBox.Phase, scale: Double) {
        switch phase {
        case .changed:
            cleanPinch = scale
        case .ended:
            let steps = cleanPinch < 0.8 ? 1 : cleanPinch > 1.25 ? -1 : 0
            cleanPinch = 1
            guard steps != 0, let chat = sessionID else { return }
            guard let level = CleanChatLevels.nudge(chat, by: steps, surface: .regular) else { return }
            host?.toast("\(CleanSetting.current.name(of: level)) · \(level.caption)")
        }
    }
}

/// The closure a pinch's two signals share, kept for as long as the gesture is.
final class CleanPinchBox: @unchecked Sendable {
    enum Phase { case changed, ended }

    let handle: @Sendable (Phase, Double) -> Void
    init(_ handle: @escaping @Sendable (Phase, Double) -> Void) { self.handle = handle }
}
