import CAdw
import CGtkShim
import Foundation

/// Where a party popover may stand when the pill that opens it is not at the bottom of a wide
/// window: how far it is moved sideways to keep its edge with the window's, and the tallest it may
/// be before it scrolls rather than run off the screen.
struct PartyFit {
    let ceiling: Int32?
    let shift: Int32
}

extension PartyPopover {
    /// Puts the content of a party that may have to fit a small screen in the scroller it would
    /// need there. A party that always has the room is its content and nothing else.
    func fitted(_ shell: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        guard fit != nil else { return shell }
        let scroll = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_propagate_natural_height(op(scroll), 1)
        gtk_scrolled_window_set_child(op(scroll), shell)
        fitScroll = scroll
        return scroll
    }

    /// Lays the owner's fit on content about to be shown: the sideways shift goes to the popover,
    /// and content taller than the ceiling scrolls at that height. Read at every opening, since
    /// the window may have moved to a smaller screen since the last.
    func refit() {
        guard let fit = fit?() else { return }
        gtk_popover_set_offset(ptr(popover), fit.shift, 0)
        guard let scroll = fitScroll else { return }
        gtk_scrolled_window_set_max_content_height(op(scroll), -1)
        gtk_scrolled_window_set_policy(op(scroll), GTK_POLICY_NEVER, GTK_POLICY_NEVER)
        guard let ceiling = fit.ceiling, Self.height(of: scroll) > ceiling else { return }
        gtk_scrolled_window_set_policy(op(scroll), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_max_content_height(op(scroll), ceiling)
    }

    /// How tall content asks to be at the party's width.
    @discardableResult
    static func height(of content: UnsafeMutablePointer<GtkWidget>) -> Int32 {
        var least: Int32 = 0
        var natural: Int32 = 0
        var ignoredA: Int32 = 0
        var ignoredB: Int32 = 0
        gtk_widget_measure(
            content, GTK_ORIENTATION_VERTICAL, width, &least, &natural, &ignoredA, &ignoredB)
        return natural
    }
}
