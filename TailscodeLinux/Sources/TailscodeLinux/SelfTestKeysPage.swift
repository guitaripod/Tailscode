import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// A page that has the keyboard is typed into as in any browser: every plain key is left to it and does
    /// nothing else. Escape gives the keyboard back to the app, whose scrolling keys then move the page. What is
    /// only about a chat does nothing in such a pane, and the command line opens there all the same. The page here
    /// reaches for the keyboard five times a second and is not to have it unless it is given. Without an engine to
    /// show pages with there is nothing to try.
    static func checkAPageIsTypedInto(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        guard tailscode_web_available() != 0 else { return }
        let vim = Preferences.vimComposer
        defer {
            Preferences.setVimComposer(vim)
            pane.leaveSlots()
        }
        Preferences.setVimComposer(true)
        pane.showWeb(.page(tallPage))
        guard let page = pane.page else { throw SelfTestFailure("keys: no page") }
        try expect(brainPump(30, until: { place(of: page) == 0 && !page.slot.isLoading }), "a page comes in: \(page.slot.phase)")
        pane.leaveComposer()

        hand.press("i")
        try expect(brainPump(1, until: { page.keyboard == .page }), "i goes into the page: \(focused(hand))")
        hand.press("nj/1G <Tab>")
        try expect(
            hand.leftToThePage == "nj/1G \t" && page.keyboard == .page && tailscode_key_popover(hand.window) == nil,
            "what is typed there is the page's: “\(hand.leftToThePage)” \(focused(hand))")
        try expect(place(of: page) == 0, "and moves nothing by the app's hand: \(page.slot.title)")
        let bare = KeyLayer.shared.worn(on: hand.window).filter { $0.cap.count == 1 && $0.cap.first?.isLetter == true }
        try expect(bare.isEmpty, "so no control promises a bare letter: \(bare.map(\.id))")
        hand.press("<Esc>")
        try expect(page.keyboard == .commands, "Escape gives the keyboard back: \(focused(hand))")
        _ = brainPump(1)
        try expect(page.keyboard == .commands, "and the page does not take it by itself: \(focused(hand))")
        hand.press("jjj")
        try expect(brainPump(4, until: { place(of: page) == 180 }), "to the keys that scroll, now the page: \(page.slot.title)")
        hand.press("G")
        try expect(brainPump(4, until: { (place(of: page) ?? 0) > 5000 }), "down to its end: \(page.slot.title)")
        hand.press("gg")
        try expect(brainPump(4, until: { place(of: page) == 0 }), "and up to its top: \(page.slot.title)")

        hand.press("<C-A-m>")
        try expect(tailscode_key_popover(hand.window) == nil && page.keyboard == .commands, "a page has no model to choose")
        try checkTheCommandLineOverAPage(pane, page, hand, expect)
        try checkAnAddressIsGiven(pane, page, hand, expect)
    }

    private static func checkTheCommandLineOverAPage(
        _ pane: ChatPane, _ page: WebPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        guard let menu = pane.commandMenu else { throw SelfTestFailure("keys: no command menu") }
        hand.press(":")
        try expect(
            brainPump(1, until: { menu.isUp }) && gtk_widget_is_ancestor(menu.popover, pane.root) != 0,
            ": opens the command line in a pane without a chat")
        let place = gtk_popover_get_child(ptr(menu.popover)).flatMap { Gtk.bounds(of: $0, in: pane.root) }
        try expect(place.map { $0.y >= 0 } == true, "under the pane's head: \(String(describing: place))")
        let offered = menu.reading.split(separator: " ").first { $0.hasPrefix("rows=") }.flatMap { Int($0.dropFirst(5)) } ?? 0
        try expect(offered > 60, "with what the app does: \(menu.reading)")
        hand.press("<Esc>")
        _ = brainPump(0.3)
        try expect(
            !menu.isUp && page.keyboard == .commands,
            "and Escape puts it away, with the keyboard where it was and not in the page: \(focused(hand))")
    }

    /// An address opened with Enter leaves the keyboard with the commands for whoever writes with vim, and in the
    /// page for everybody else, who has no other way of saying that the page is what they want to type into.
    private static func checkAnAddressIsGiven(
        _ pane: ChatPane, _ page: WebPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        for vim in [true, false] {
            Preferences.setVimComposer(vim)
            hand.press("<C-l>")
            try expect(page.keyboard == .address && page.slot.isAsking, "the address is asked for: \(focused(hand))")
            hand.press("<Esc>")
            _ = brainPump(0.3)
            try expect(
                !page.slot.isAsking && page.keyboard == .commands, "and Escape goes back to the page: \(focused(hand))")
            hand.press("<C-l><CR>")
            let next: WebKeyboard = vim ? .commands : .page
            try expect(
                brainPump(4, until: { page.keyboard == next && !page.slot.isAsking }),
                "with vim \(vim ? "on" : "off") an address given leaves the keyboard with \(next): \(focused(hand))")
        }
        hand.press("<Esc>")
        pane.focusComposer()
        try expect(
            brainPump(1, until: { page.keyboard == .page }) && !pane.editor.hasKeyboard,
            "without vim, coming to such a pane goes into its page and never into the box under it: \(focused(hand))")
        hand.press("<Esc>")
    }

    /// How far down the page is, which it says in its title.
    private static func place(of page: WebPane) -> Int? { page.slot.pageTitle.flatMap(Int.init) }

    private static var tallPage: String {
        let source = """
            <title>0</title><body style="height:9000px"><input id="one" autofocus>
            <script>
            addEventListener('scroll', () => { document.title = Math.round(scrollY) })
            setInterval(() => { if (!document.hasFocus()) { one.blur(); one.focus({ preventScroll: true }) } }, 200)
            </script>
            """
        return "data:text/html," + (source.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
    }
}
