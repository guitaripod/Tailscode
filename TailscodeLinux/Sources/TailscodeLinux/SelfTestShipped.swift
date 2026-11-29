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
        try expect(words(in: header) == ["SHIPPED", "Read by Pennyroyal on desk"], "the heading says who read the rows")

        let offer = SidebarRow.shippedOffer(ShippedDemo.candidate, onAccept: {}, onDecline: {})
        g_object_ref_sink(UnsafeMutableRawPointer(offer))
        defer { g_object_unref(UnsafeMutableRawPointer(offer)) }
        let offered = words(in: offer)
        try expect(offered.first == "Pennyroyal is running on desk", "the offer names the model and its machine")
        try expect(offered.contains(ShippedWords.offerAction) && offered.contains(ShippedWords.offerDismiss), "with yes and not now")

        try expect(ShippedDemo.scene(.partial, now: now).board.caveat == "desk is still reading its history", "a server still reading is named")
        try expect(ShippedDemo.scene(.offer, now: now).offer?.label == "Pennyroyal", "the offer state carries the model")
        try expect(ShippedDemo.scene(.reading, now: now).reading == "Pennyroyal", "the reading state names the reader")

        let css = MatrixTheme.css(for: MatrixTheme.palette)
        for rule in [".shipped-why {", ".shipped-offer {", ".pill-pinned {", ".pill-offline {", ".pill-needs {"] {
            try expect(css.contains(rule), "the stylesheet has \(rule)")
        }
        try expect(ShippedDesk.shared.isMuted, "the desk is muted under a selftest, so no model is asked")
        return checks
    }
}
