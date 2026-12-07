import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The Shipped results, asserted where this client can lose them: every state the section has
    /// builds its rows, a row says the commit, how far it got and where it happened, the model's
    /// sentence sits on the first row only, and every class a row wears has a rule to wear.
    static func checkShipped() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("shipped: \(label)") }
            checks += 1
        }
        func words(in widget: UnsafeMutablePointer<GtkWidget>) -> [String] {
            var found: [String] = []
            if tailscode_is_label(widget) != 0, let text = gtk_label_get_text(op(widget)) {
                found.append(String(cString: text))
            }
            var child = gtk_widget_get_first_child(widget)
            while let next = child {
                found.append(contentsOf: words(in: next))
                child = gtk_widget_get_next_sibling(next)
            }
            return found
        }
        let now = Date()
        for state in ShippedDemo.State.allCases {
            let scene = ShippedDemo.scene(state, now: now)
            try expect(scene.board.rows.count == 3, "\(state.rawValue) finds the three pill commits")
            try expect(scene.board.answers, "\(state.rawValue) has a section")
        }
        let ranked = ShippedDemo.scene(.ranked, now: now)
        let first = SidebarRow.shipped(ranked.board.rows[0], namesServer: true) {}
        g_object_ref_sink(UnsafeMutableRawPointer(first))
        defer { g_object_unref(UnsafeMutableRawPointer(first)) }
        let said = words(in: first)
        try expect(said.contains("Keep the pill's width when its model changes, so the row does not jump"), "a row leads with the commit")
        try expect(said.contains("pushed"), "and says how far it got")
        try expect(said.contains { $0.hasPrefix("3h ago · composer jumps when I switch models · atlas · desk") }, "and when, in which chat and where")
        try expect(said.contains("It stopped the row jumping when the model changes."), "the model's sentence is on its pick")
        let second = SidebarRow.shipped(ranked.board.rows[1], namesServer: false) {}
        g_object_ref_sink(UnsafeMutableRawPointer(second))
        defer { g_object_unref(UnsafeMutableRawPointer(second)) }
        try expect(words(in: second).count == 3, "and on no other row")
        try expect(words(in: second).contains("not pushed"), "work that has not left its machine says so")
        try expect(SidebarRow.shippedPillClass(.local) == "pill-needs", "and wears the warning pill")

        let header = SidebarRow.shippedHeader(
            ShippedWords.header(count: 3, total: 3), note: ShippedWords.ranked(by: "Pennyroyal", place: "on desk"))
        g_object_ref_sink(UnsafeMutableRawPointer(header))
        defer { g_object_unref(UnsafeMutableRawPointer(header)) }
        try expect(words(in: header) == ["SHIPPED", "\u{2726}", "Read by Pennyroyal on desk"], "the heading says who read the rows")

        let offer = SidebarRow.shippedOffer(ShippedDemo.candidate, onAccept: {}, onDecline: {})
        g_object_ref_sink(UnsafeMutableRawPointer(offer))
        defer { g_object_unref(UnsafeMutableRawPointer(offer)) }
        let offered = words(in: offer)
        try expect(offered.contains("Pennyroyal is running on desk"), "the offer names the model and its machine")
        try expect(offered.contains(ShippedWords.offerAction) && offered.contains(ShippedWords.offerDismiss), "with yes and not now")

        try expect(ShippedDemo.scene(.partial, now: now).board.caveat == "desk is still reading its history", "a server still reading is named")
        try expect(ShippedDemo.scene(.offer, now: now).offer?.label == "Pennyroyal", "the offer state carries the model")
        try expect(ShippedDemo.scene(.reading, now: now).reading == "Pennyroyal", "the reading state names the reader")

        let peek = ShippedPeek()
        g_object_ref_sink(UnsafeMutableRawPointer(peek.widget))
        defer { g_object_unref(UnsafeMutableRawPointer(peek.widget)) }
        peek.show(ShippedDemo.face(.plain, now: now), namesServer: true)
        try expect(peek.isShown, "typed words with commits slide the card in")
        let plainWords = words(in: peek.widget)
        try expect(plainWords.first == "SHIPPED", "the card is headed as what shipped")
        try expect(plainWords.contains(ShippedWords.more(0)), "and its foot says Return searches every chat")
        try expect(
            !plainWords.contains { $0.hasPrefix("Read by") || $0.hasSuffix("reading these…") },
            "with no reader, no one is said to read")
        peek.show(ShippedDemo.face(.reading, now: now, serial: 1), namesServer: true)
        try expect(words(in: peek.widget).contains("Pennyroyal is reading these…"), "while the model reads, the card says who")
        peek.show(ShippedDemo.face(.ranked, now: now, serial: 2), namesServer: true)
        let rankedWords = words(in: peek.widget)
        try expect(rankedWords.contains("Read by Pennyroyal on desk"), "once it has read, the card says who did")
        try expect(rankedWords.contains("It stopped the row jumping when the model changes."), "and its pick leads with its sentence")
        peek.show(ShippedDemo.face(.invite, now: now, serial: 3), namesServer: true)
        let invited = words(in: peek.widget)
        try expect(invited.contains(ShippedWords.invite) && invited.contains(ShippedWords.inviteAction), "nobody to read them invites a model of the person's own")
        peek.show(ShippedDemo.face(.offer, now: now, serial: 4), namesServer: true)
        try expect(words(in: peek.widget).contains("Pennyroyal is running on desk"), "a running model is offered in the card")
        peek.show(ShippedLive.Face(serial: 5, query: "zzz", board: nil), namesServer: true)
        try expect(!peek.isShown, "words with no commits take the card away")

        let css = MatrixTheme.css(for: MatrixTheme.palette)
        for rule in [
            ".shipped-why {", ".shipped-offer {", ".pill-pinned {", ".pill-offline {", ".pill-needs {", ".shipped-peek {",
            ".shipped-peek.reading {", "@keyframes shipped-breathe", ".shipped-rise {", ".shipped-sink {", ".shipped-more {",
            ".shipped-spark.reading {",
        ] {
            try expect(css.contains(rule), "the stylesheet has \(rule)")
        }
        try expect(ShippedDesk.shared.isMuted, "the desk is muted under a selftest, so no model is asked")
        return checks
    }
}
