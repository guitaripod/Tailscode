import AppKit
import TailscodeCore

/// A sheet made ready for a press that has not come yet: dressed in what it would say, laid out and
/// drawn in its window, and out of sight.
extension ModelChooserSheet {
    var isInSheet: Bool { presenter != nil }

    /// Whether somebody has this sheet open, or it is still on its way out.
    var isUp: Bool {
        presenter.map { $0.state != .closed } ?? (sheetWindow?.sheetParent != nil)
    }

    /// Takes a sheet nobody will open again out of its window.
    func discard() {
        presenter?.teardown()
        sheetWindow?.close()
    }

    /// Whether this sheet says word for word what the order would have it say.
    func isReady(for order: ModelChooserOrder, ask: ModelChooserAsk) -> Bool {
        !isUsed && worn == ask && order.draws(as: self.order)
            && Date().timeIntervalSince(wornAt) < ModelChooserShelf.goodFor
    }

    /// Whether this sheet can be told what another order says. The week is laid once, with the
    /// board it was made from, so another week, or none, takes a sheet of its own.
    func canWear(_ ask: ModelChooserAsk) -> Bool {
        guard ModelChooserShelf.shared.take(ask).knowsTheWeek == showsTheWeek else { return false }
        return !showsTheWeek || worn.readsTheWeek(as: ask)
    }

    /// Tells the sheet what this opening says. One that already says it only learns what its
    /// presses do now.
    func wear(_ next: ModelChooserOrder, ask: ModelChooserAsk) {
        let ready = isReady(for: next, ask: ask)
        let sameMasters = order.masters == next.masters
        order = next
        quotas = next.quotas
        guard !ready else { return }
        worn = ask
        wornAt = Date()
        setsLevel = false
        hoverRow = nil
        hoverToken += 1
        field.stringValue = ""
        chooser = ModelChooserShelf.shared.take(ask)
        chooser.setLookInRail(railStands)
        if !sameMasters { layMasters() }
        rebuildMachines()
        rebuild()
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        revealCursor()
        isUsed = false
    }

    /// Lays the sheet out where it will be uncovered. The one that stands in a window of its own
    /// is laid out in that window, which nobody has ordered in.
    func standBy(in host: NSWindow) {
        if let presenter {
            presenter.standBy(in: host)
        } else {
            sheetWindow?.layoutIfNeeded()
        }
    }

    /// Draws what was laid out and puts it out of sight.
    func drawAhead() {
        presenter?.drawAhead()
    }

    /// Whether the sheet stands laid out and drawn in this window at the window's size now.
    func stands(in host: NSWindow) -> Bool {
        guard let presenter else { return true }
        return presenter.stands(in: host)
    }
}
