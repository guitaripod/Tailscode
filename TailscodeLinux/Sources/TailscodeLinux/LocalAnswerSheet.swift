import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// `LocalAnswerCard` in a window over the one that asked, where what was asked for has no chat to stand
/// in: a new chat on this computer, or setting it up for its own sake. It goes away by itself when the
/// server is there.
final class LocalAnswerSheet: @unchecked Sendable {
    nonisolated(unsafe) private static var active: LocalAnswerSheet?
    static var isOpen: Bool { active != nil }

    /// How long the window waits for the first look, which this computer's own port ends in milliseconds.
    private static let quiet: UInt32 = 200

    private let card = LocalAnswerCardView()
    private let hold: Gtk.WeakWidget
    private var isUp = false

    static func present(over parent: UnsafeMutablePointer<GtkWidget>?) {
        guard active == nil else {
            redraw()
            return
        }
        let (window, content, actions) = Dialogs.windowWithActions(
            title: LinuxLocalChats.reading.setUpToAnswer, parent: parent, width: 560)
        let made = LocalAnswerSheet(window: window)
        active = made
        gtk_box_append(ptr(content), made.card.widget)
        made.growWithCard()
        let cancel = Gtk.button(Localized.text("Cancel")) { close() }
        cancel.closesItsWindow()
        gtk_box_append(ptr(actions), cancel)
        Gtk.connect(UnsafeMutableRawPointer(window), "destroy") { gone() }
        redraw()
        LocalAnswerDesk.shared.sit(made)
        Gtk.after(quiet) { [weak made] in made?.comeUp() }
    }

    private init(window: UnsafeMutablePointer<GtkWidget>) {
        hold = Gtk.WeakWidget(window)
    }

    /// Once, with the first thing the look finds: come up before it, the window would show one line and jump.
    private func comeUp() {
        guard !isUp, let window = hold.widget else { return }
        isUp = true
        gtk_window_present(ptr(window))
    }

    /// GTK keeps the height a window came with, so what the card says later would stand behind the
    /// scroller's edge.
    private func growWithCard() {
        guard let scroller = Self.scroller(of: card) else { return }
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_NEVER)
    }

    private static func scroller(of card: LocalAnswerCardView) -> UnsafeMutablePointer<GtkWidget>? {
        gtk_widget_get_ancestor(card.widget, gtk_scrolled_window_get_type())
    }

    /// What the open sheet says, once all of it is in sight.
    static var inSight: LocalAnswerCard? {
        guard let card = active?.card, let scroller = scroller(of: card),
            let place = gtk_scrolled_window_get_vadjustment(op(scroller)),
            gtk_adjustment_get_page_size(place) > 0,
            gtk_adjustment_get_upper(place) - gtk_adjustment_get_page_size(place) < 1
        else { return nil }
        return card.shown
    }

    /// The keyboard goes to the first press there is as it comes, which is once the first look is over.
    static func redraw() {
        guard let sheet = active else { return }
        let (card, hadPress) = (sheet.card, sheet.card.hasPress)
        card.show(LocalAnswerDesk.shared.card())
        if !hadPress { card.takeKeyboard() }
        if LocalAnswerDesk.shared.hasWord { sheet.comeUp() }
    }

    static func close() {
        guard let window = active?.hold.widget else { return }
        gtk_window_destroy(ptr(window))
    }

    /// However the window went, whoever asked is not waiting on it any more.
    private static func gone() {
        guard let made = active else { return }
        active = nil
        LocalAnswerDesk.shared.leave(made)
        LocalAnswerDesk.shared.dismissSheet()
    }
}
