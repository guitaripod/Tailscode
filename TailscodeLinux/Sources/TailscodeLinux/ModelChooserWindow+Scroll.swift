import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// Where the chooser's list stands: the position a rebuild holds while it settles, and the focused row brought into view.
extension ModelChooserWindow {
    /// Puts the list back where the reader left it, then brings the focused row into view if the
    /// cursor is what moved — never stealing focus from the search field, because a chooser you
    /// type into cannot hand the caret to the list every time the cursor moves.
    func settle(at held: Double?, revealingCursor: Bool) {
        holdScroll(at: held)
        guard revealingCursor, chooser.cursor < rowWidgets.count else { return }
        holdScroll(at: nil)
        reveal(rowWidgets[chooser.cursor], attempts: Self.revealAttempts)
    }

    /// How many frames a row just built is waited for before it is given up on: a family opened by
    /// the press that asked for the row has not been measured on the first.
    static let revealAttempts = 6

    func reveal(_ rowHold: Gtk.WeakWidget, attempts: Int) {
        let listHold = Gtk.WeakWidget(list)
        let scrollerHold = Gtk.WeakWidget(scroller)
        Gtk.after(attempts == Self.revealAttempts ? 1 : 16) { [weak self] in
            guard let widget = rowHold.widget,
                let listWidget = listHold.widget,
                let scrollerWidget = scrollerHold.widget,
                let adjustment = gtk_scrolled_window_get_vadjustment(op(scrollerWidget))
            else { return }
            let offset = tailscode_widget_offset_y(widget, ptr(listWidget))
            guard offset >= 0, gtk_widget_get_height(widget) > 0,
                gtk_adjustment_get_upper(adjustment) >= offset + Double(gtk_widget_get_height(widget))
            else {
                if attempts > 1 { Gtk.onMain { [weak self] in self?.reveal(rowHold, attempts: attempts - 1) } }
                return
            }
            let page = gtk_adjustment_get_page_size(adjustment)
            let height = Double(gtk_widget_get_height(widget))
            let value = gtk_adjustment_get_value(adjustment)
            if offset < value {
                gtk_adjustment_set_value(adjustment, max(0, offset - 8))
            } else if offset + height > value + page {
                gtk_adjustment_set_value(
                    adjustment,
                    min(
                        max(0, offset + height - page + 8),
                        max(0, gtk_adjustment_get_upper(adjustment) - page)))
            }
        }
    }

    /// A held position, re-asserted for as long as the rebuild is still settling.
    ///
    /// One attempt is not enough, in both directions. `gtk_adjustment_set_value` clamps against
    /// the adjustment's *current* upper, so a position set before the rebuilt box has been
    /// measured is clamped to the top; and a box emptied and refilled passes through a state where
    /// it is one row tall, which clamps a position that had already been set correctly. Either way
    /// the list ends at zero. So the wanted value is held and re-applied on every height the
    /// scroller reports (`notify::upper`) until the rebuild has stopped changing size, and then
    /// let go — a reader who scrolls after that owns the position again.
    func applyPendingScroll() {
        guard let wanted = pendingScroll,
            let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))
        else { return }
        let page = gtk_adjustment_get_page_size(adjustment)
        let ceiling = max(0, gtk_adjustment_get_upper(adjustment) - page)
        gtk_adjustment_set_value(adjustment, min(max(0, wanted), ceiling))
    }

    /// How long a rebuild is given to stop changing height. Long enough to outlast the frame the
    /// box is refilled on, short enough that it can never be mistaken for the app resisting a
    /// scroll the reader made.
    static let settleWindow: UInt32 = 250

    func holdScroll(at value: Double?) {
        pendingScroll = value
        applyPendingScroll()
        guard value != nil else { return }
        let token = scrollGeneration + 1
        scrollGeneration = token
        Gtk.after(Self.settleWindow) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.scrollGeneration == token else { return }
                self.pendingScroll = nil
            }
        }
    }
}
