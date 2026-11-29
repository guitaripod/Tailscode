import UIKit

/// Where the open Megatron of a turn waits while its row is out of the window. A row that scrolls
/// away gives its cell to another row, and one that comes back is handed a cell that never held
/// it: making the stage, its list and its footer again cost the main thread forty to sixty
/// milliseconds, four frames of a 120 Hz display every time an open turn came on screen. One is
/// kept, because one turn is open at a time, and it goes when its turn closes, when its chat
/// goes and when the device is short of memory.
@MainActor
final class BrainOpenShelf {
    private var kept: (turnID: String, view: BrainOpenView)?
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.clear() }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// Whether an open Megatron is waiting, and whose.
    var keptTurnID: String? { kept?.turnID }

    /// Keeps a row's open Megatron for the row that shows the turn next.
    func keep(_ view: BrainOpenView, for turnID: String) {
        if let kept, kept.view !== view { discard(kept.view) }
        view.dismissReader()
        view.removeFromSuperview()
        kept = (turnID, view)
    }

    /// The open Megatron kept for a turn, handed over.
    func take(for turnID: String) -> BrainOpenView? {
        guard let kept, kept.turnID == turnID else { return nil }
        self.kept = nil
        return kept.view
    }

    /// Lets go of what is kept unless it is `turnID`'s: the turn that was open has closed.
    func keepOnly(_ turnID: String?) {
        guard let kept, kept.turnID != turnID else { return }
        clear()
    }

    func clear() {
        guard let kept else { return }
        self.kept = nil
        discard(kept.view)
    }

    private func discard(_ view: BrainOpenView) {
        view.dismissReader()
        view.removeFromSuperview()
    }
}
