import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A lead's peers stand under it on Home")
struct HomePeersTests {
    typealias F = ChatListFixtures

    private func entry(
        _ id: String, of lead: String? = nil, on machine: String = "studio", ago: TimeInterval = 600, active: Bool = false
    ) -> SessionEntry {
        let made = F.entry(id, on: machine, ago: ago, active: active)
        guard let lead else { return made }
        var session = made.session
        session.askedBy = PeerAskedBy(
            machine: "studio", sessionID: lead, title: "Mushroom game", model: "Opus", run: "\(id)#1")
        return SessionEntry(
            profileID: made.profileID, profileName: made.profileName, host: made.host, backendType: made.backendType,
            session: session)
    }

    private func peer(
        _ id: String, _ presence: SessionPresence = .unobserved, ago: TimeInterval = 600, unread: Bool = false,
        on machine: String = "studio", away: Bool = false
    ) -> SessionRowModel {
        F.row(entry(id, of: "lead", on: machine, ago: ago), presence: presence, unread: unread, unreachable: away)
    }

    private func ids(_ rows: [SessionRowModel]) -> [String] { F.ids(rows) }

    private func band(_ section: SessionSection, _ rows: [SessionRowModel], limits: HomeBandLimits = .phone) -> [String] {
        let peers = HomePeers(rows)
        return HomeBoard.bands(rows: peers.leads, limits: limits, peers: peers)
            .first { $0.section == section }.map { ids($0.rows) } ?? []
    }

    @Test("A peer chat is never a row of its own while its lead is here, and stays one when it is not")
    func leadsAndPeers() {
        let lead = F.row(entry("lead"))
        let rows = [lead, peer("astra"), F.row(entry("qwen", of: "gone"))]
        let filed = HomePeers(rows)
        #expect(ids(filed.leads) == ["lead", "qwen"])
        #expect(ids(filed.peers(of: lead.entry)) == ["astra"])
        #expect(filed.peers(of: rows[2].entry).isEmpty)
    }

    @Test("A lead two servers list holds its peers once, and a peer listed twice is one line")
    func neverTwice() {
        let twins = [F.row(entry("lead", on: "a")), F.row(entry("lead", on: "b"))]
        let filed = HomePeers(twins + [peer("astra", .awaitingApproval), peer("astra", .awaitingApproval)])
        #expect(ids(filed.peers(of: twins[0].entry)) == ["astra"])
        #expect(filed.peers(of: twins[1].entry).isEmpty)
        #expect(filed.lift(twins[0].entry) == .needsYou)
        #expect(filed.lift(twins[1].entry) == nil)
    }

    @Test("A peer that waits lifts its lead into NEEDS YOU from below RECENT's foot, and one at work into WORKING")
    func liftsTheLead() {
        let others = (0..<20).map { F.row(F.entry("other-\($0)")) }
        let lead = F.row(entry("lead"))
        #expect(band(.recent, others + [lead, peer("astra")]).contains("lead") == false)
        #expect(band(.needsYou, others + [lead, peer("astra", .awaitingApproval), peer("qwen", .running(nil))]) == ["lead"])
        #expect(band(.working, others + [lead, peer("astra", .running(nil))]) == ["lead"])
        #expect(band(.working, others + [lead, peer("astra")]).isEmpty)
        let pinned = F.row(entry("lead"), pinned: true)
        #expect(band(.needsYou, [pinned, peer("astra", .stalled(tasks: 1))]) == ["lead"])
        #expect(band(.pinned, [pinned, peer("astra", .stalled(tasks: 1))]).isEmpty)
    }

    @Test("Three lines at most, a waiting peer first, and the rest counted")
    func capped() throws {
        let peers =
            [peer("done-1"), peer("done-2")] + (1...4).map { peer("work-\($0)", .running(nil), ago: Double(1000 - $0)) }
            + [peer("ask", .awaitingApproval)]
        let lines = try #require(PeerLines(peers))
        #expect(ids(lines.shown) == ["ask", "work-1", "work-2"])
        #expect(lines.foot?.counts == [.working: 2])
        #expect(lines.foot?.title == "2 working")
        #expect(lines.foot?.spoken == "2 peers, 2 working")
    }

    @Test("However many wait for the person, every one has its line")
    func waitingIsNeverHidden() throws {
        for asking in 1...12 {
            for working in 0...5 {
                let peers = (0..<working).map { peer("w\($0)", .running(nil)) } + (0..<asking).map { peer("a\($0)", .awaitingApproval) }
                let lines = try #require(PeerLines(peers))
                #expect(lines.shown.count { $0.state.needsYou } == asking)
                #expect(lines.foot?.counts[.waiting] == nil)
                #expect(lines.shown.count + (lines.foot?.hidden ?? 0) == peers.count)
                #expect(lines.shown.count <= max(asking, PeerLineLimit.lines) + 1)
            }
        }
    }

    @Test("Peers that are over take no room, however many, until the person opens them")
    func settledTakesNoRoom() throws {
        #expect(PeerLines([peer("a")]) == nil)
        #expect(PeerLines([peer("a"), peer("b"), peer("c", away: true)]) == nil)
        #expect(PeerLines([SessionRowModel]()) == nil && PeerLines([SessionRowModel](), open: true) == nil)
        let mixed = try #require(PeerLines([peer("a"), peer("b"), peer("w", .running(nil))]))
        #expect(ids(mixed.shown) == ["w"])
        #expect(mixed.foot == nil)
        let one = try #require(PeerLines([peer("a")], open: true))
        #expect(ids(one.shown) == ["a"])
        #expect(one.foot?.title == "Show fewer")
    }

    @Test("A failure is a line until it is read, and takes no room after")
    func failureIsNewsOnce() throws {
        let rest = [peer("a"), peer("b")]
        let news = try #require(PeerLines(rest + [peer("bad", .failed, unread: true)]))
        #expect(ids(news.shown) == ["bad"])
        #expect(news.foot == nil)
        #expect(PeerLines(rest + [peer("bad", .failed)]) == nil)
    }

    @Test("Opened, every peer is drawn, what is live first and the oldest first, with the way back")
    func opened() throws {
        let peers = [peer("a", ago: 900), peer("b", ago: 800), peer("w", .running(nil))]
        let lines = try #require(PeerLines(peers, open: true))
        #expect(ids(lines.shown) == ["w", "a", "b"])
        #expect(lines.foot?.title == "Show fewer")
        let live = try #require(PeerLines([peer("w", .running(nil))], open: true))
        #expect(live.foot == nil)
    }

    @Test("A peer wears the avatar its own chat wears")
    func wearsItsOwnFace() {
        let astra = peer("astra", .running(nil))
        #expect(PeerFace(astra) == PeerFace(crest: AgentCrest.read(astra.entry), standing: .working))
    }

    @Test("A line says its state in a word, and its machine only when that is not its lead's")
    func lineWords() {
        let lead = entry("lead")
        func facts(_ row: SessionRowModel) -> HomePeerLine {
            HomePeerLine(
                peer: row, title: row.title, lead: lead, leadTitle: "Mushroom game")
        }
        #expect(facts(peer("a", .running(nil))).machine == nil)
        #expect(facts(peer("a", .running(nil), on: "arch")).machine == "arch")
        #expect(facts(peer("a", .running(nil))).note == "working")
        #expect(facts(peer("a", .awaitingApproval)).note == "waits for you")
        #expect(facts(peer("a", .failed)).note == "failed")
        #expect(facts(peer("a")).note == "done")
        #expect(facts(peer("a", on: "arch")).spoken == "chat a, Done, on arch, Peer of Mushroom game")
    }

    private func run(
        _ session: String?, _ state: PeerRunState, started: TimeInterval = 0, asks: [PeerAsk]? = nil, chat: PeerChatRef? = nil
    ) -> SubagentSummary {
        SubagentSummary(
            id: "peer:\(session ?? "-")\(started)", title: "Astra", updatedAt: F.now,
            peer: PeerRun(
                run: "astra#1", handle: "astra", name: "Astra", role: .work, model: "m", machine: "arch", server: "arch",
                sessionID: session, state: state, asks: asks, startedAt: F.now.addingTimeInterval(started), chat: chat))
    }

    @Test("What the lead's server says of a run stands under what this device watches, and work is the listing's to say")
    func ledgerReadings() {
        var desk = PeerRunDesk()
        desk.hear(
            [
                run("ask", .waitsForPerson, asks: [PeerAsk(id: "1", title: "swift test", tool: "Bash")]),
                run("bad", .failed), run("away", .waitingForMachine), run("busy", .working), run("over", .done),
                run("seen", .waitsForPerson), run("again", .failed), run("again", .working, started: 60), run(nil, .failed),
            ], of: "lead")
        let presence = desk.presence(under: ["seen": .running("Bash")])
        #expect(presence["ask"] == .awaitingApproval)
        #expect(presence["bad"] == .failed)
        #expect(presence["away"] == .running(nil))
        #expect(presence["seen"] == .running("Bash"))
        #expect(presence["busy"] == nil && presence["over"] == nil && presence["again"] == nil)
        #expect(desk.asks["ask"] == ApprovalAsk(lead: "Wants to run", object: "swift test"))
        desk.keep([entry("other")])
        #expect(desk.presence(under: [:]).isEmpty)
    }

    @Test("Only a lead whose peers can have news is asked, and each once")
    func whoIsAsked() {
        let lead = entry("lead")
        let old = PeerRunDesk.recent * 2
        var desk = PeerRunDesk()
        func asked(_ entries: [SessionEntry]) -> [String] { desk.leadsToAsk(entries, now: F.now).map(\.session.id) }
        #expect(asked([lead, entry("other")]).isEmpty)
        #expect(asked([lead, entry("a", of: "lead", ago: old)]).isEmpty)
        #expect(asked([lead, entry("a", of: "lead"), entry("b", of: "lead")]) == ["lead"])
        #expect(asked([entry("a", of: "gone", active: true)]).isEmpty)
        desk.hear([run("a", .waitsForPerson)], of: "lead")
        #expect(asked([lead, entry("a", of: "lead", ago: old)]) == ["lead"])
        desk.hear([run("a", .done)], of: "lead")
        #expect(asked([lead, entry("a", of: "lead")]).isEmpty)
        #expect(asked([lead, entry("a", of: "lead", active: true)]) == ["lead"])
    }
}
