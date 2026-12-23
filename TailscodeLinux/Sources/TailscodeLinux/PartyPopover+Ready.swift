import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The party kept laid out between the presses that open it.
///
/// Reading the party is a few milliseconds; styling its cards, shaping their words and measuring
/// them is most of what a press used to wait for. So the content outlives an opening: it is built
/// before the first press, says every change in place while nobody looks, and a press only checks
/// it and shows it. One chat's party is kept, and the quick ask's beside it.
extension PartyPopover {
    nonisolated(unsafe) private static var keptParties: [Kept] = []
    private static let mostKept = 2

    private struct Kept {
        weak var party: PartyPopover?
    }

    /// Whether the content stands in the popover, for a press to show as it is.
    var isBuilt: Bool { grid != nil && gtk_popover_get_child(ptr(popover)) != nil }

    /// Has the content standing before the press that shows it, once the main loop has been left
    /// alone for `delay` milliseconds.
    func warmUp(after delay: UInt32 = 0) {
        guard !isShown else { return }
        restTurn += 1
        let turn = restTurn
        Gtk.after(delay) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.restTurn == turn, !self.isShown else { return }
                self.warmNow()
            }
        }
    }

    private func warmNow() {
        guard gtk_widget_get_root(popover) != nil else { return }
        if isBuilt { reload() } else { stand() }
        if let content = gtk_popover_get_child(ptr(popover)) { Self.height(of: content) }
    }

    private func stand() {
        retire()
        Self.keep(self)
        gtk_popover_set_child(ptr(popover), fitted(build()))
    }

    /// Keeps this party's content and lets go of the one longest unopened.
    private static func keep(_ party: PartyPopover) {
        keptParties.removeAll { $0.party == nil || $0.party === party }
        keptParties.insert(Kept(party: party), at: 0)
        while keptParties.count > mostKept, let last = keptParties.last?.party, !last.isShown {
            keptParties.removeLast()
            last.letGo()
        }
    }

    private func letGo() {
        retire()
        gtk_popover_set_child(ptr(popover), nil)
    }

    /// Has the content the popover is about to show say what is true now, building it when no
    /// opening was foreseen. GTK sizes a popover's surface from what it holds at the moment it is
    /// presented, and pops it down again if content that arrives later needs more room than that
    /// surface has, so this runs before the popup and never after, and the list a search fills
    /// lives in a stack the size of the six cards, so typing never asks the surface for another
    /// point.
    func fillForPopup() {
        let start = ContinuousClock.now
        isShown = true
        restTurn += 1
        let stood = isBuilt
        if stood { reload() } else { stand() }
        refit()
        ModelNews.markSeen()
        hooks.foresee(nil)
        Self.catchUpCatalogs()
        Trace.mark("party \(stood ? "ready" : "built") \(AskTimer.microseconds(since: start))us")
        Trace.markAfterFrames(of: popover, 2) {
            "party shown \(AskTimer.microseconds(since: start))us"
        }
    }

    private static func catchUpCatalogs() {
        Task {
            var servers: [(profileID: String, backend: any CodingAgentBackend)] = []
            for profile in await ServerDirectory.shared.profiles() {
                if let backend = await ServerDirectory.shared.backend(for: profile) {
                    servers.append((profile.id, backend))
                }
            }
            await ModelCatalogFollow.catchUp(servers)
        }
    }

    /// The popover has gone. The content goes back to the six at once, and reads the chat again a
    /// moment later, when whatever this opening changed has settled.
    func rest() {
        isShown = false
        guard isBuilt else { return }
        settleOnSix()
        warmUp(after: Self.afterClosing)
    }

    private static let afterClosing: UInt32 = 160
}
