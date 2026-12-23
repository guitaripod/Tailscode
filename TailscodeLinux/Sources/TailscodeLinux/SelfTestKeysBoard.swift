import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// A board of designs is walked, scrolled, built from and left by key, and the mock on it is a page: while the
    /// keyboard is in it every key is the mock's, until Escape hands the keyboard back to the board.
    static func checkADesignBoard(_ expect: (Bool, String) throws -> Void) throws {
        guard tailscode_web_available() != 0 else { return }
        let hand = try opened {
            DesignBoardWindow.present(
                board: DesignDemo.board, pages: DesignDemo.pages, parent: nil, send: { _ in }, notice: { _ in })
        }
        defer { if isUp(hand) { gtk_window_destroy(ptr(hand.window)) } }
        let captions = DesignDemo.board.artboards.map(\.caption)
        func keys(building letter: String) -> [String: String] {
            Dictionary(uniqueKeysWithValues: captions.enumerated().map { ($1, "\($0 + 1)") } + [("Build \(letter)", cap("enter"))])
        }
        try expect(worn(hand) == keys(building: "A"), "every design says its key and so does building one: \(worn(hand))")
        for (key, letter) in [("l", "B"), ("<Right>", "C"), ("l", "A"), ("h", "C"), ("<Left>", "B"), ("1", "A"), ("3", "C"), ("7", "C")] {
            hand.press(key)
            try expect(worn(hand) == keys(building: letter), "\(key) shows \(letter): \(worn(hand))")
        }
        guard let page = tailscode_key_page(hand.window) else { throw SelfTestFailure("keys: the board shows no page") }
        let narrow = gtk_widget_get_width(page)
        hand.press("n")
        try expect(brainPump(1, until: { gtk_widget_get_width(page) > narrow + 200 }), "n gives the notes' room to the mock")
        hand.press("n")
        try expect(brainPump(1, until: { gtk_widget_get_width(page) == narrow }), "and back to them")

        hand.press("i")
        try expect(hand.isOn(page), "i goes into the mock, which may have fields of its own")
        hand.press("hl1n")
        try expect(
            hand.leftToThePage == "hl1n" && gtk_widget_get_width(page) == narrow && worn(hand).isEmpty,
            "where every key is the mock's and no control promises one: \(hand.leftToThePage) \(worn(hand))")
        hand.press("<Esc>")
        try expect(isUp(hand) && !hand.isOn(page) && worn(hand) == keys(building: "C"), "Escape hands the keyboard back: \(worn(hand))")
        hand.press("jG")
        try expect(isUp(hand) && worn(hand) == keys(building: "C"), "and the keys that scroll are read as such")

        var asked = try opened { hand.press("<CR>") }
        try expect(asked.window != hand.window && isUp(hand), "Enter asks about building it")
        asked.press("<Esc>")
        try expect(brainPump(1, until: { !isUp(asked) }), "which Escape takes back")
        let more = DesignBoardState(directory: "").anotherTitle
        for _ in 0..<12 where hand.focus.map(Tip.visibleWords) != more { hand.press("<S-Tab>") }
        try expect(hand.focus.map(Tip.visibleWords) == more, "Tab goes to the other things to ask for")
        try expect(worn(hand)["Build C"] == nil, "and Enter is no longer said to build: \(worn(hand))")
        asked = try opened { hand.press("<CR>") }
        try expect(KeyTarget.tagged(on: asked.window).contains { Tip.visibleWords(in: $0.widget) == "Send" }, "it presses that one")
        asked.press("<Esc>")
        try expect(brainPump(1, until: { !isUp(asked) }) && isUp(hand), "taken back as well")
        hand.press("<Esc>")
        try expect(brainPump(1, until: { !isUp(hand) }), "and Escape on the board puts it away")
    }
}
