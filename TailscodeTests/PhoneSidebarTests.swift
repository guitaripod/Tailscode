import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing
import TailscodeCore
import MidgarStage
import MidgarUI
import UIKit

@testable import Tailscode

/// The iPhone's drawer and the iPad's sidebar read one outline, so whatever the iPad lists the phone lists too, in the
/// same order, from a listing with every kind of row down to an empty one.
@MainActor
struct PhoneSidebarTests {
    private static var full: ChatListDigest {
        ChatListDigest(
            servers: [
                ChatListDigest.Server(id: "arch", name: "Arch", backend: .openCode, live: 2, unreachable: false),
                ChatListDigest.Server(id: "mac", name: "Mac", backend: .claudeCode, live: 0, unreachable: true),
            ],
            live: 2, archived: 3,
            pinned: [
                ChatListDigest.Pinned(key: "arch/one", title: "Fix the build", backend: .openCode, activity: .working, unread: true),
                ChatListDigest.Pinned(key: "mac/two", title: "Ship it", backend: .claudeCode, activity: nil, unread: false),
            ])
    }

    private func iPadListing(_ digest: ChatListDigest) -> [String] {
        let sidebar = SidebarViewController()
        sidebar.loadViewIfNeeded()
        sidebar.render(SidebarReading(digest: digest))
        return sidebar.listedIDs
    }

    @Test(arguments: [true, false])
    func drawerListsWhatTheIPadLists(full: Bool) {
        let digest = full ? Self.full : ChatListDigest()
        let iPad = iPadListing(digest)
        #expect(iPad.contains("place.home"))
        #expect(PhoneSidebar.listedIDs(PhoneSidebar.Facts(digest: digest)) == iPad)
    }

    @Test func fullListingReachesEveryKindOfRow() {
        let ids = PhoneSidebar.listedIDs(PhoneSidebar.Facts(digest: Self.full))
        for id in ["chats.archived", "server.arch", "server.mac", "pinned.arch/one", "pinned.mac/two"] {
            #expect(ids.contains(id))
        }
    }

    @Test func emptyListingHasNoServersPinsOrArchive() {
        let ids = PhoneSidebar.listedIDs(PhoneSidebar.Facts())
        #expect(!ids.contains { $0.hasPrefix("server.") || $0.hasPrefix("pinned.") || $0 == "chats.archived" })
    }

    private func rows(_ facts: PhoneSidebar.Facts) -> [String: MidgarSidebarRow] {
        Dictionary(uniqueKeysWithValues: PhoneSidebar.content(facts).allItems.compactMap { item -> (String, MidgarSidebarRow)? in
            if case .row(let row) = item.kind { (item.id, row) } else { nil }
        })
    }

    /// The drawer draws what the iPad's sidebar draws: machines and pinned chats in their agent's colour, and work going
    /// on now moving, a machine that cannot be reached never.
    @Test func machinesAndPinsWearTheirAgentsColourAndWorkMoves() {
        var facts = PhoneSidebar.Facts(digest: Self.full)
        facts.isRendering = true
        let rows = rows(facts)
        #expect(rows["server.arch"]?.tint == MidgarColor(AgentType.openCode.brandColor))
        #expect(rows["pinned.mac/two"]?.tint == MidgarColor(AgentType.claudeCode.brandColor))
        let moving = Set(rows.filter(\.value.isLive).keys)
        #expect(moving == ["place.video", "chats.live", "server.arch", "pinned.arch/one"], "\(moving)")
        #expect(self.rows(PhoneSidebar.Facts()).values.allSatisfy { !$0.isLive })
    }

    /// Every place and chat scope wears a colour of its own, so no two in one list share a hue.
    @Test func everyPlaceAndScopeWearsItsOwnColour() {
        let places: [SidebarPlace] = [.home, .agents, .usage, .schedules, .delegate, .video, .images, .masters]
        let placeTints = places.map(SidebarOutline.tint(of:))
        #expect(Set(placeTints).count == places.count)
        let scopes: [SidebarScope] = [.all, .live, .saved, .archived]
        #expect(Set(scopes.map { SidebarOutline.tint(of: $0, in: Self.full) }).count == scopes.count)
        let rows = rows(PhoneSidebar.Facts(digest: Self.full))
        #expect(rows["chats.live"]?.tint == MidgarColor(UIColor.systemRed))
    }

    /// The Colosseum stands among the places as its portal: under the row's own id, saying what goes on in there, and
    /// asking for the view behind it by the one picture the drawer answers with it.
    @Test func theColosseumIsAPortalAmongThePlaces() throws {
        var digest = Self.full
        digest.signal = PresenceSignal.aggregate([.working, .needsApproval])
        let items = PhoneSidebar.content(PhoneSidebar.Facts(digest: digest)).allItems
        let item = try #require(items.first { $0.id == "place.agents" })
        guard ColosseumGlimpseView.isAvailable else {
            guard case .row = item.kind else {
                Issue.record("without Metal the Colosseum keeps its row")
                return
            }
            return
        }
        guard case .window(let window) = item.kind else {
            Issue.record("the Colosseum is a window")
            return
        }
        #expect(window == SidebarOutline.portal(digest.signal))
        #expect(window.title == SidebarOutline.title(of: .agents) && window.art == SidebarOutline.portalArt)
        #expect(window.detail == digest.signal.spoken && window.detail?.isEmpty == false)
        #expect(items.count { if case .window = $0.kind { true } else { false } } == 1)
    }

    /// The agents of the chats at work, then of those touched last, stand over the places as a shelf of their faces,
    /// each saying what it does while its turn is open; a tap on one goes to that chat.
    @Test func recentChatsAreAShelfOfAgentFaces() throws {
        func entry(_ id: String, _ backend: AgentType, task: String? = nil) -> SessionEntry {
            var session = AgentSession(
                id: id, agentType: backend, title: "Chat \(id)", createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date())
            session.agentTask = task
            return SessionEntry(profileID: "arch", profileName: "arch", host: "arch", backendType: backend, session: session)
        }
        var facts = PhoneSidebar.Facts(digest: Self.full)
        facts.recent = [
            PhoneSidebar.Recent(entry: entry("a", .openCode, task: "Running the tests"), isLive: true, look: "dark"),
            PhoneSidebar.Recent(entry: entry("b", .claudeCode), isLive: false, look: "dark"),
        ]
        let content = PhoneSidebar.content(facts)
        let recent = try #require(content.sections.first)
        #expect(recent.id == "recent")
        guard recent.items.count == 1, case .shelf(let shelf) = recent.items[0].kind else {
            Issue.record("recent chats are one shelf")
            return
        }
        #expect(shelf.items.map(\.id) == facts.recent.map { "recent." + ChatSelection.key($0.entry) })
        guard case .row(let live) = shelf.items[0].kind, case .row(let idle) = shelf.items[1].kind else {
            Issue.record("a shelf holds rows")
            return
        }
        #expect(!live.isLive && live.art?.shape == .icon)
        #expect(live.art?.key.hasPrefix("face.") == true)
        #expect(live.art != idle.art)
        #expect(live.subtitle == "Running the tests")
        #expect(live.spokenLabel?.contains("opencode") == true)
        #expect(!idle.isLive)
        #expect(PhoneSidebar.listedIDs(facts) == PhoneSidebar.listedIDs(PhoneSidebar.Facts(digest: Self.full)))
    }

    /// Chats at work take the shelf before chats touched later, and the shelf never holds more than it shows.
    @Test func workingChatsLeadTheShelf() {
        func entry(_ id: String) -> SessionEntry {
            let session = AgentSession(
                id: id, agentType: .claudeCode, title: id, createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date())
            return SessionEntry(profileID: "arch", profileName: "arch", host: "arch", backendType: .claudeCode, session: session)
        }
        let entries = ["a", "b", "c", "d", "e"].map(entry)
        let live: Set<String> = ["d", "b"]
        let faced = PhoneSidebar.faced(entries) { live.contains($0.session.id) }
        #expect(faced.map(\.entry.session.id) == ["b", "d", "a"])
        #expect(faced.map(\.isLive) == [true, true, false])
        #expect(PhoneSidebar.faced(entries) { _ in false }.map(\.entry.session.id) == ["a", "b", "c"])
        #expect(PhoneSidebar.faced([]) { _ in true }.isEmpty)
    }

    /// The drawer's digest skips the joined key per chat; it must still count and order exactly what joining every key
    /// would, over a fleet where one session id lives on two machines, a pin points at a chat that is gone and the
    /// archive holds a chat that is not listed.
    @Test(arguments: 0..<40)
    func digestAgreesWithJoiningEveryKey(seed: Int) {
        var random = SeededRandom(seed: UInt64(seed + 1))
        let machines = ["arch", "mac", "deck"]
        let servers = machines.map {
            ConnectionProfile(id: $0, name: $0.capitalized, backend: .openCode, baseURL: URL(string: "http://\($0):4096")!)
        }
        let entries = (0..<random.below(60)).map { index in
            let machine = machines[random.below(machines.count)]
            let session = AgentSession(
                id: "s\(random.below(30))", agentType: .openCode, title: "Chat \(index)",
                createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: Double(index)))
            return SessionEntry(profileID: machine, profileName: machine, host: machine, backendType: .openCode, session: session)
        }
        let keys = entries.map { SessionPinStore.key($0.profileID, $0.session.id) } + ["arch/gone", "deck/s99"]
        let pins = (0..<random.below(8)).map { _ in keys[random.below(keys.count)] }
        let archivedLines = Set((0..<random.below(10)).map { _ in keys[random.below(keys.count)] })
        let archived = Set(archivedLines.map {
            let slash = $0.firstIndex(of: "/")!
            return ArchivedChatStore.ChatKey(profileID: String($0[..<slash]), sessionID: String($0[$0.index(after: slash)...]))
        })
        let isLive: (SessionEntry) -> Bool = { $0.session.updatedAt.timeIntervalSince1970.truncatingRemainder(dividingBy: 3) == 0 }
        let digest = ChatListDigest(
            entries: entries, servers: servers, unreachable: ["mac"], pins: pins, archived: archived, isLive: isLive)

        let byKey = Dictionary(entries.map { (SessionPinStore.key($0.profileID, $0.session.id), $0) }) { first, _ in first }
        #expect(digest.pinned.map(\.key) == pins.compactMap { byKey[$0].map { ChatSelection.key($0) } })
        #expect(digest.archived == entries.count { archivedLines.contains(ArchivedChatStore.key($0.profileID, $0.session.id)) })
        #expect(digest.live == entries.count(where: isLive))
        #expect(digest.servers.map(\.live) == machines.map { machine in entries.count { $0.profileID == machine && isLive($0) } })
        #expect(digest.servers.map(\.unreachable) == [false, true, false])
        #expect(digest.pinned.map { $0.activity != nil } == pins.compactMap { byKey[$0].map(isLive) }, "a live pinned chat is working")
    }

    /// The sidebar's light is the rain in the theme's colours on both of its stages, and its share of ultracode's rainbow
    /// starts at none, grows with each chat at ultracode and never passes half.
    @Test func theSidebarRainsAndFallsInUltracodeAsChatsRunAtIt() {
        let ink = MidgarHeroColor(red: 0.2, green: 0.8, blue: 0.4)
        let inks = ProStage.Inks(accent: ink, info: ink, special: ink, surface: ink, label: ink)
        let floor = ProStage.floorLook(inks)
        #expect(floor.atmosphere == .rain)
        #expect(floor.motes == .none)
        #expect(floor.glintShare == 0)
        #expect(floor.palette.allSatisfy { $0 == ProStage.lit(ink) })
        #expect(ProStage.sidebarLook(inks, for: .symbol(ProStage.proSymbol), ultracode: 1).atmosphere == .rain)
        let shares = (0...8).map { ProStage.floorLook(inks, ultracode: $0).glintShare }
        #expect(shares[0] == 0)
        #expect(shares[1] == 0.25)
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(shares.allSatisfy { $0 <= 0.5 })
        #expect(ProStage.ultracodeGlints.count == Ultracode.rainbowStops.count - 1)
    }
}

/// A generator that gives the same fleet for the same seed, so a failing case can be run again.
private struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func below(_ bound: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(max(bound, 1)))
    }
}
