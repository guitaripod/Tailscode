import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// The Shipped results, proved on real cells laid out at a sidebar's width: every state the
    /// section has builds its rows, a row says the commit, how far it got and where it happened,
    /// the model's sentence sits on its pick only, and no row's layout is ambiguous.
    static func checkShipped() throws -> Int {
        var checks = 0
        func claim(_ holds: Bool, _ words: String) throws {
            guard holds else { throw SelfTestFailure("shipped case failed: \(words)") }
            checks += 1
        }
        let width: CGFloat = 300
        func laid<Cell: NSView>(_ cell: Cell) -> Cell {
            cell.translatesAutoresizingMaskIntoConstraints = false
            cell.widthAnchor.constraint(equalToConstant: width).isActive = true
            cell.layoutSubtreeIfNeeded()
            return cell
        }
        let now = Date()
        for state in ShippedDemo.State.allCases {
            let scene = ShippedDemo.scene(state, now: now)
            try claim(scene.board.rows.count == 3, "\(state.rawValue) finds the three pill commits")
            try claim(scene.board.answers, "\(state.rawValue) has a section")
        }
        let ranked = ShippedDemo.scene(.ranked, now: now)
        let first = SidebarShippedCell()
        first.configure(with: ranked.board.rows[0], namesServer: true)
        _ = laid(first)
        try claim(first.said.title == "Keep the pill's width when its model changes, so the row does not jump", "a row leads with the commit")
        try claim(first.said.reach == "pushed", "and says how far it got")
        try claim(first.said.detail == "3h ago · composer jumps when I switch models · atlas · desk", "and when, in which chat and where")
        try claim(first.said.why == "It stopped the row jumping when the model changes.", "the model's sentence is on its pick")
        try claim(!first.hasAmbiguousLayout && first.fittingSize.height > 50, "the pick's row lays out, three lines tall")
        let second = SidebarShippedCell()
        second.configure(with: ranked.board.rows[1], namesServer: false)
        _ = laid(second)
        try claim(second.said.why == nil, "and on no other row")
        try claim(second.said.reach == "not pushed", "work that has not left its machine says so")
        try claim(second.fittingSize.height < first.fittingSize.height, "a row without a sentence is shorter")
        try claim(!second.hasAmbiguousLayout, "and lays out")
        first.configure(with: ranked.board.rows[1], namesServer: false)
        first.layoutSubtreeIfNeeded()
        try claim(first.said.why == nil, "a recycled row drops the sentence it wore")

        let header = SidebarShippedHeaderCell()
        header.configure(
            title: ShippedWords.header(count: 3, total: 3),
            note: ShippedWords.ranked(by: "Pennyroyal", place: "on desk"))
        _ = laid(header)
        try claim(header.said == ["SHIPPED", "Read by Pennyroyal on desk"], "the heading says who read the rows")
        header.configure(title: ShippedWords.header(count: 3, total: 3, closest: true), note: nil)
        try claim(header.said == ["SHIPPED · CLOSEST"], "and that the rows are only the closest when no commit says every word")

        var answered: [Bool] = []
        let offer = SidebarShippedOfferCell()
        offer.configure(text: ShippedWords.offer(ShippedDemo.candidate)) { answered.append($0) }
        _ = laid(offer)
        try claim(offer.said == ["Pennyroyal is running on desk", ShippedWords.offerAction, ShippedWords.offerDismiss], "the offer names the model and its machine, with yes and not now")
        try claim(!offer.hasAmbiguousLayout, "and lays out")
        offer.answer(true)
        offer.answer(false)
        try claim(answered == [true, false], "each press answers once")

        try claim(ShippedDemo.scene(.partial, now: now).board.caveat == "desk is still reading its history", "a server still reading is named")
        try claim(ShippedDemo.scene(.offer, now: now).offer?.label == "Pennyroyal", "the offer state carries the model")
        try claim(ShippedDemo.scene(.reading, now: now).reading == "Pennyroyal", "the reading state names the reader")
        try claim(!SidebarRow.shippedHeader("Shipped", nil).isPressable && !SidebarRow.shippedOffer("x").isPressable, "a heading and an offer are not rows to press")
        try claim(SidebarRow.shipped(ranked.board.rows[0], namesServer: false).isPressable, "a commit is")
        try claim(ShippedDesk.shared.isMuted, "the desk is muted under a selftest, so no model is asked")
        return checks
    }
}
