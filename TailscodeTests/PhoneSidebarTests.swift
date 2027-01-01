import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing
import TailscodeCore
import MidgarBoardUI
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

    /// The bug board's card is the last thing on both sides of the window, and only where there is a board.
    @Test func boardClosesTheOutlineWhereThereIsOne() {
        let reading = SidebarReading(digest: Self.full)
        let with = SidebarOutline.sections(reading, hasBoard: true)
        #expect(with.last?.1 == [.board])
        #expect(!SidebarOutline.sections(reading, hasBoard: false).contains { $0.0 == .board })
        #expect(SidebarOutline.id(.board) == MidgarBugBoard.sidebarItem().id)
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
        #expect(moving == ["place.studio", "chats.live", "server.arch", "pinned.arch/one"], "\(moving)")
        #expect(self.rows(PhoneSidebar.Facts()).values.allSatisfy { !$0.isLive })
    }

    /// Every place and chat scope wears a colour of its own, so no two in one list share a hue.
    @Test func everyPlaceAndScopeWearsItsOwnColour() {
        let places: [SidebarPlace] = [.home, .journal, .usage, .schedules, .delegate, .studio, .masters, .downloads]
        let placeTints = places.map(SidebarOutline.tint(of:))
        #expect(Set(placeTints).count == places.count)
        let scopes: [SidebarScope] = [.all, .live, .saved, .archived]
        #expect(Set(scopes.map { SidebarOutline.tint(of: $0, in: Self.full) }).count == scopes.count)
        let rows = rows(PhoneSidebar.Facts(digest: Self.full))
        #expect(rows["chats.live"]?.tint == MidgarColor(UIColor.systemRed))
    }

    /// The Colosseum plays across the drawer's top as a picture alone: no row, card or window of either side bar leads
    /// into it, and the places begin with Home.
    @Test func theColosseumIsAPictureAcrossTheTopAndNoWayIn() {
        let content = PhoneSidebar.content(PhoneSidebar.Facts(digest: Self.full))
        #expect(content.canopy == (ColosseumGlimpseView.isAvailable ? SidebarOutline.portalArt : nil))
        #expect(content.allItems.first?.id == "place.home")
        #expect(!content.allItems.contains { $0.id == "place.agents" || $0.title == "Colosseum" })
        #expect(content.allItems.allSatisfy { if case .window = $0.kind { false } else { true } })
        #expect(!iPadListing(Self.full).contains("place.agents"))
    }

    /// No chat stands in the list but the pinned ones.
    @Test func noRecentChatIsListed() {
        let content = PhoneSidebar.content(PhoneSidebar.Facts(digest: Self.full))
        #expect(content.allItems.allSatisfy { if case .shelf = $0.kind { false } else { true } })
        #expect(content.sections.map(\.id) == ["section.places", "section.chats", "section.servers", "section.pinned"] + content.sections.map(\.id).dropFirst(4))
    }

    /// The one in a side bar stands still and asks nobody anything until it is woken, takes what its head covers and how
    /// much of its foot melts from its margins, and never takes a touch.
    @Test func thePortalWaitsToBeWokenAndReadsItsMargins() {
        let portal = ColosseumGlimpseView.portal()
        portal.frame = CGRect(x: 0, y: 0, width: 337, height: 270)
        portal.insetsLayoutMarginsFromSafeArea = false
        portal.layoutMargins = UIEdgeInsets(top: 130, left: 0, bottom: 40, right: 0)
        #expect(portal.insets == ColosseumScreen.Insets(top: 130, bottom: 40))
        #expect(!portal.isUserInteractionEnabled && portal.accessibilityElementsHidden)
        #expect(portal.heard == nil)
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
