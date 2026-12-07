import AppKit
import CodingAgentKit
import CoreSpotlight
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
        try claim(!SidebarRow.shippedInvite.isPressable, "and neither is the line that asks to set a model up")

        let invite = SidebarShippedOfferCell()
        invite.configure(text: ShippedWords.invite, action: ShippedWords.inviteAction, hint: ShippedWords.inviteHint) { _ in }
        _ = laid(invite)
        try claim(invite.said == [ShippedWords.invite, ShippedWords.inviteAction, ShippedWords.offerDismiss], "nobody to read them invites a model of the person's own")
        try claim(!invite.hasAmbiguousLayout, "and the invitation lays out")

        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 600))
        let peek = ShippedPeekView()
        host.addSubview(peek)
        NSLayoutConstraint.activate([
            peek.topAnchor.constraint(equalTo: host.topAnchor),
            peek.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            peek.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        ])
        host.layoutSubtreeIfNeeded()
        peek.show(ShippedDemo.face(.plain, now: now), namesServer: true)
        host.layoutSubtreeIfNeeded()
        try claim(peek.isShown && peek.said.first == "SHIPPED", "typed words with commits open the card under the box")
        try claim(peek.said.last == ShippedWords.more(0), "and its foot says Return searches every chat")
        try claim(peek.said.count == 5, "with three commits in it and nobody said to read them")
        peek.show(ShippedDemo.face(.reading, now: now, serial: 1), namesServer: true)
        try claim(peek.said.contains("Pennyroyal is reading these…"), "while the model reads, the card says who")
        peek.show(ShippedDemo.face(.ranked, now: now, serial: 2), namesServer: true)
        try claim(
            peek.said.contains("Read by Pennyroyal on desk")
                && peek.said.contains("It stopped the row jumping when the model changes."),
            "once it has read, the card says who did, and its pick leads with its sentence")
        peek.show(ShippedDemo.face(.invite, now: now, serial: 3), namesServer: true)
        try claim(peek.said.contains(ShippedWords.inviteAction), "the card asks to set a model up when nobody could read")
        peek.show(ShippedDemo.face(.offer, now: now, serial: 4), namesServer: true)
        try claim(peek.said.contains("Pennyroyal is running on desk"), "and offers a model already running")
        try claim(!peek.hasAmbiguousLayout, "the card lays out")
        peek.show(ShippedLive.Face(serial: 5, query: "zzz", board: nil), namesServer: true)
        try claim(!peek.isShown, "words with no commits close the card")
        try claim(ShippedDesk.shared.isMuted, "the desk is muted under a selftest, so no model is asked")
        return checks
    }
}

extension SelfTest {
    /// The repository panel and the system's ways in, proved on this Mac: the panel's layers and
    /// owners from the fixture repository, the Services menu entry the Info.plist declares and the
    /// words it hands over, and a Spotlight result read back into the chat it names.
    static func checkGitStrata() throws -> Int {
        var checks = 0
        func claim(_ holds: Bool, _ words: String) throws {
            guard holds else { throw SelfTestFailure("git strata case failed: \(words)") }
            checks += 1
        }
        let panel = GitPanelViewController(
            state: GitStrataDemo.state(), title: GitStrataDemo.hereTitle, here: GitStrataDemo.here,
            herePlace: "desk", known: GitStrataDemo.makers(), makers: nil, openChat: { _ in },
            patch: { _ in nil }, commit: { _ in nil }, openDiff: { _, _, _ in })
        panel.loadView()
        panel.view.layoutSubtreeIfNeeded()
        let said = panel.said
        try claim(said.first == "reconnect-backoff", "the panel leads with the branch")
        try claim(said.contains("origin/reconnect-backoff · fetched 40m ago"), "the header's table is one line")
        try claim(said.contains("This chat") && said.contains("“Tests time out on CI” · running") && said.contains("Not traced to a chat"), "the working tree is read by whose it is")
        try claim(said.contains("Not pushed · 2") && said.contains("origin/reconnect-backoff") && said.contains("v2.3 · 3d ago"), "the history is its layers")
        try claim(said.contains("Fix the flaky WebSocket reconnect test") && said.contains("Why do drops say nothing"), "inside a layer, the chats that made its commits")
        try claim(said.contains("Hold the socket open across a suspend"), "a commit is its subject's first clause")
        try claim(!said.contains { $0.contains("9f3a21c8") }, "no row leads with a hash")

        let services = Bundle.main.infoDictionary?["NSServices"] as? [[String: Any]] ?? []
        try claim(services.contains { $0["NSMessage"] as? String == "findChat" }, "the Services menu entry is declared")
        try claim(MacServices.shared.responds(to: NSSelectorFromString("findChat:userData:error:")), "and answered")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("tailscode.selftest.services"))
        pasteboard.clearContents()
        pasteboard.setString("  e8fce608  \nsecond line", forType: .string)
        var found: [String] = []
        MacServices.shared.onFind = { found.append($0) }
        defer { MacServices.shared.onFind = nil }
        var refusal: NSString = ""
        MacServices.shared.findChat(pasteboard, userData: nil, error: &refusal)
        try claim(found == ["e8fce608"], "the service hands over the selection's first line, trimmed")
        pasteboard.clearContents()
        pasteboard.setString("   ", forType: .string)
        MacServices.shared.findChat(pasteboard, userData: nil, error: &refusal)
        try claim(found.count == 1 && refusal.length > 0, "an empty selection is refused in words")
        pasteboard.releaseGlobally()

        guard let link = ShippedSpotlight.link(sessionID: "s3", profileID: "arch", hash: "e8fce608") else {
            throw SelfTestFailure("git strata case failed: a link is made")
        }
        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: link]
        try claim(CommitSpotlight.link(from: activity)?.absoluteString == link, "a Spotlight result is the chat's own link")
        try claim(CommitSpotlight.link(from: NSUserActivity(activityType: "elsewhere")) == nil, "and nothing else is")
        let item = CommitSpotlight.searchable(ShippedSpotlight.items(ShippedDemo.index()).first!)
        try claim(item.domainIdentifier == ShippedSpotlight.domain && item.attributeSet.title != nil, "an item carries the commit's words")
        return checks
    }
}
