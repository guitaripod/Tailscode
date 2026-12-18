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

    @Test("A fold opens by itself while a peer works, and the person's toggle wins after")
    func foldsOpenWhileWorking() {
        let working = F.row(F.entry("astra", active: true))
        let idle = F.row(F.entry("qwen"))
        var folds = PeerFolds()
        #expect(folds.isOpen("lead", peers: [working, idle]))
        #expect(!folds.isOpen("lead", peers: [idle]))
        folds.toggle("lead", peers: [working])
        #expect(!folds.isOpen("lead", peers: [working]))
        folds.toggle("lead", peers: [working])
        #expect(folds.isOpen("lead", peers: [idle]))
    }

    @Test("Home's bands keep a lead and leave its peers' chats under it")
    func homeKeepsLeadsOnly() {
        let rows = [F.row(F.entry("lead")), peer("astra", of: "lead"), peer("qwen", of: "gone")]
        #expect(PeerNesting.leadsOnly(rows).map(\.entry.session.id) == ["lead", "qwen"])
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
