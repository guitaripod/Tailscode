import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Peer chats nest under their lead")
struct PeerNestingTests {
    typealias F = ChatListFixtures

    private func peer(_ id: String, of lead: String, on machine: String = "arch") -> SessionRowModel {
        let entry = F.entry(id, on: machine)
        var session = entry.session
        session.askedBy = PeerAskedBy(
            machine: "studio", sessionID: lead, title: "Mushroom game", model: "Opus", run: "\(id)#1")
        return F.row(
            SessionEntry(
                profileID: entry.profileID, profileName: entry.profileName, host: entry.host,
                backendType: entry.backendType, session: session))
    }

    @Test("A peer chat leaves the sections and waits under its lead, newest first")
    func nestsUnderTheLead() {
        let lead = F.row(F.entry("lead"))
        let sections: [(ChatListSection, [ChatListItem])] = [
            (.working, [.chat(peer("astra", of: "lead"))]),
            (.recent(.today), [.chat(lead), .chat(peer("qwen", of: "lead")), .chat(F.row(F.entry("other")))]),
        ]
        let nesting = PeerNesting.nest(sections)
        #expect(nesting.sections.map(\.0) == [.recent(.today)])
        #expect(nesting.sections.first?.1.flatMap(\.entries).map(\.session.id) == ["lead", "other"])
        #expect(nesting.peers["lead"]?.map(\.entry.session.id) == ["astra", "qwen"])
        #expect(nesting.orphanLines.isEmpty)
    }

    @Test("A peer chat whose lead is not in the list stays and says whom it works for")
    func orphanKeepsItsRow() {
        let sections: [(ChatListSection, [ChatListItem])] = [
            (.recent(.today), [.chat(peer("astra", of: "elsewhere")), .chat(F.row(F.entry("other")))])
        ]
        let nesting = PeerNesting.nest(sections)
        #expect(nesting.sections.first?.1.count == 2)
        #expect(nesting.peers.isEmpty)
        #expect(nesting.orphanLines["astra"] == "for Mushroom game on studio")
    }

    private let working = F.row(F.entry("astra", active: true))
    private let idle = F.row(F.entry("qwen"))

    @Test("Live peers stand open and counted by themselves, and what is over is neither drawn nor counted")
    func foldsHoldTheLiveOnes() {
        let folds = PeerFolds()
        #expect(folds.fold("lead", peers: [working, idle]) == PeerFold(shown: [working], count: 1, open: true))
        #expect(folds.fold("lead", peers: [idle, idle]) == nil)
        #expect(folds.fold("lead", peers: [idle], narrowed: true) == PeerFold(shown: [idle], count: 1, open: true))
    }

    @Test("A press shuts the line and opens it again")
    func pressingTheLine() {
        var folds = PeerFolds()
        folds.toggle("lead", peers: [working, idle])
        #expect(folds.fold("lead", peers: [working, idle]) == PeerFold(shown: [], count: 1, open: false))
        #expect(folds.fold("lead", peers: [idle]) == nil)
        folds.toggle("lead", peers: [working, idle])
        #expect(folds.fold("lead", peers: [working, idle])?.shown == [working])
    }

    @Test("The lead's menu brings back every peer and puts them away")
    func menuShowsAll() {
        var folds = PeerFolds()
        #expect(folds.offer("lead", peers: [idle]) == "Show 1 peer")
        #expect(folds.offer("lead", peers: [working, idle]) == "Show 2 peers")
        #expect(folds.offer("lead", peers: [working]) == nil && folds.offer("lead", peers: []) == nil)
        folds.toggleAll("lead")
        #expect(folds.fold("lead", peers: [working, idle])?.count == 2)
        #expect(folds.offer("lead", peers: [working, idle]) == "Hide peers")
        folds.toggleAll("lead")
        #expect(folds.fold("lead", peers: [idle]) == nil)
        folds.toggleAll("lead")
        folds.toggle("lead", peers: [idle])
        #expect(folds.fold("lead", peers: [idle]) == nil)
        #expect(folds.fold("lead", peers: [working])?.open == true)
    }

    @Test("A peer chat is archived while its lead is, and back when the lead is")
    func peersFollowTheLeadIntoTheArchive() {
        let astra = peer("astra", of: "lead").entry.session
        #expect(PeerArchive(keys: ["studio/lead"]).followsLead(astra))
        #expect(PeerArchive([ArchivedChatStore.ChatKey(profileID: "studio", sessionID: "lead")]).followsLead(astra))
        #expect(!PeerArchive(keys: ["studio/other"]).followsLead(astra))
        #expect(!PeerArchive(keys: ["studio/lead"]).followsLead(F.entry("lead").session))
    }
}
