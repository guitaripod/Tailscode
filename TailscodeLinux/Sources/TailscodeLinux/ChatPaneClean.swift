import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension ChatPane {
    /// Clean moved: a reply opened or tidied, its questions picked, a model's version landing. A
    /// reply's own change is rebuilt on the main loop the idle lands on, through the row memo, and
    /// only in the pane whose chat names the changed reply; a settings preview touches no
    /// transcript. A recipe or chat-stop change rebuilds every row through the pane's pump.
    func cleanChanged(key: String?) {
        guard !isParked, let state = lastState else { return }
        guard let key else {
            scheduleCleanReload()
            return
        }
        let messages = MessageWindow.tail(of: state.messages, limit: rowTailMessages)
        guard CleanTranscript.affects(key, messages: messages) else { return }
        Trace.mark("clean toggle \(key)")
        let rows = cleanRows(for: state, messages: messages)
        applyClean(state: state, rows: rows)
        Trace.mark("clean toggle end")
    }

    /// The rows of a conversation as the pane's own build makes them, with the tail it holds and
    /// the model names its feed gives the seams, rebuilt through the row memo after a reply moved.
    private func cleanRows(for state: ConversationState, messages: [ChatMessage]) -> [TranscriptRow] {
        let profileID = entry?.profileID ?? ""
        return rowBuilder.rows(
            state: state, messages: messages,
            turnOpen: PendingSendLedger.turnIsOpen(
                running: state.status == .running, messages: state.messages,
                echoBaseline: pending.echoBaseline),
            modelName: { selection in
                ModelCatalogStore.cached(profileID).first { $0.selection == selection }?.name
            })
    }

    private func scheduleCleanReload() {
        guard !cleanRebuildPending else { return }
        cleanRebuildPending = true
        Gtk.onMain { [weak self] in
            guard let self else { return }
            self.cleanRebuildPending = false
            guard let state = self.lastState, !self.isParked else { return }
            if self.lease != nil {
                self.feed.rebuild(state)
            } else {
                self.apply(state: state, rows: self.paneRows(for: state))
            }
        }
    }

    /// A pinch on the touchpad or the screen over the transcript reads this chat one stop shorter
    /// (in) or fuller (out), once per gesture, as the same pinch does on the phone and the Mac.
    /// Each of its two signals releases the box once when the gesture goes, so each holds its own
    /// reference to it.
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
        tailscode_connect(
            UnsafeMutableRawPointer(zoom), "end", unsafeBitCast(ended, to: GCallback.self),
            Unmanaged<CleanPinchBox>.fromOpaque(box).retain().toOpaque())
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
