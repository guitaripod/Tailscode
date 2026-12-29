import CodingAgentKit
import CodingAgentKitApple
import MidgarBoardUI
import MidgarUI
import TailscodeCore
import UIKit

/// What the side of the window lists and in what order, read by the iPad's sidebar and the iPhone's drawer alike, so
/// the phone never lists less than the iPad, nor in another order or other words.
@MainActor
enum SidebarOutline {
    enum Section: Hashable, CaseIterable {
        case places, chats, servers, pinned, masters, board
    }

    enum Item: Hashable {
        case header(Section)
        case place(SidebarPlace)
        case scope(SidebarScope)
        case pinned(String)
        case master(String)
        case newMaster
        case board
    }

    static func sections(
        _ reading: SidebarReading,
        masters: MasterBoard = MasterDesk.shared.board, hasBoard: Bool = MidgarBugBoard.model != nil
    ) -> [(Section, [Item])] {
        var places: [Item] = [
            .place(.agents), .place(.home), .place(.journal), .place(.usage), .place(.schedules), .place(.delegate), .place(.studio),
            .place(.downloads),
        ]
        var result: [(Section, [Item])] = [(.places, places)]
        var chats: [Item] = [.scope(.all), .scope(.live), .scope(.saved)]
        if reading.digest.archived > 0 || reading.scope == .archived {
            chats.append(.scope(.archived))
        }
        let servers = reading.digest.servers.filter { $0.id != DeviceChat.profileID }
        if servers.count < reading.digest.servers.count { chats.append(.scope(.server(DeviceChat.profileID))) }
        result.append((.chats, chats))
        if !servers.isEmpty { result.append((.servers, servers.map { .scope(.server($0.id)) })) }
        if !reading.digest.pinned.isEmpty {
            result.append((.pinned, reading.digest.pinned.map { .pinned($0.key) }))
        }
        if masters.keepsExperts || !masters.isEmpty {
            result.append((.masters, masters.rows.map { .master($0.id) } + (masters.machines.isEmpty ? [] : [.newMaster])))
        }
        if hasBoard { result.append((.board, [.board])) }
        return result
    }

    /// The item's name outside this outline: the drawer's item ids and what a test compares.
    static func id(_ item: Item) -> String {
        switch item {
        case .header(let section): return "section.\(section)"
        case .place(let place): return "place.\(place)"
        case .scope(.server(let id)): return "server.\(id)"
        case .scope(let scope): return "chats.\(scope)"
        case .pinned(let key): return "pinned.\(key)"
        case .master(let id): return "master.\(id)"
        case .newMaster: return "master.new"
        case .board: return MidgarBugBoard.sidebarID
        }
    }

    /// One machine opens its delegate board outright; several are asked about first, from `rect` in `anchor`, exactly
    /// as Home's own delegate button asks.
    static func openDelegate(
        from presenter: UIViewController, anchor: UIView, rect: CGRect, opening open: @escaping (ConnectionProfile) -> Void
    ) {
        let servers = ConnectionController.shared.profiles
        guard servers.count > 1 else {
            if let profile = servers.first { open(profile) }
            return
        }
        let sheet = UIAlertController(title: DelegateEntryPoint.menuTitle, message: nil, preferredStyle: .actionSheet)
        for profile in servers {
            sheet.addAction(UIAlertAction(title: profile.name, style: .default) { _ in open(profile) })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = anchor
        sheet.popoverPresentationController?.sourceRect = rect
        presenter.present(sheet, animated: true)
    }

    static func title(of section: Section) -> String {
        switch section {
        case .places, .board: return ""
        case .masters: return MasterWords.title
        case .chats: return String(localized: "Chats")
        case .servers: return String(localized: "Servers")
        case .pinned: return String(localized: "Pinned")
        }
    }

    static func title(of place: SidebarPlace) -> String {
        switch place {
        case .home: return String(localized: "Home")
        case .agents: return "Colosseum"
        case .journal: return JournalWords.title
        case .usage: return String(localized: "Usage")
        case .schedules: return ScheduleWords.title
        case .masters: return MasterWords.title
        case .delegate: return DelegateEntryPoint.title
        case .studio: return StudioEntryPoint.title
        case .downloads: return Localized.text("Downloads")
        }
    }

    /// What the Colosseum's portal is asked for by, on the drawer and on the iPad's sidebar.
    static let portalArt = MidgarSidebarArt("colosseum")

    /// The Colosseum's portal, in the words of `signal`: the same name, symbol and shape on either side bar.
    static func portal(_ signal: PresenceSignal) -> MidgarSidebarWindow {
        MidgarSidebarWindow(title: title(of: .agents), symbol: symbol(of: .agents), art: portalArt, detail: signal.spoken)
    }

    static func symbol(of place: SidebarPlace) -> String {
        switch place {
        case .home: return "house"
        case .agents: return AgentsPresenter.symbol
        case .journal: return JournalWords.symbol
        case .usage: return "gauge.with.dots.needle.33percent"
        case .schedules: return "clock"
        case .masters: return MasterStyle.symbol
        case .delegate: return DelegateEntryPoint.symbol
        case .studio: return StudioEntryPoint.symbol
        case .downloads: return "arrow.down.circle"
        }
    }

    /// Each place's own colour, so the eye finds it by hue before it reads the word, as Settings marks its places.
    static func tint(of place: SidebarPlace) -> UIColor {
        switch place {
        case .home: .systemBlue
        case .agents: .systemGreen
        case .journal: .systemMint
        case .usage: .systemOrange
        case .schedules: .systemIndigo
        case .masters: .systemPurple
        case .delegate: .systemTeal
        case .studio: .systemPink
        case .downloads: .systemYellow
        }
    }

    /// A scope's colour; a machine wears its agent's instead.
    static func tint(of scope: SidebarScope, in digest: ChatListDigest) -> UIColor {
        switch scope {
        case .all: .systemCyan
        case .live: .systemRed
        case .saved: .systemOrange
        case .archived: .systemBrown
        case .server(let id): digest.servers.first { $0.id == id }.map { MachineMark.color(profileID: id, backend: $0.backend) } ?? .systemGray
        }
    }

    static func title(of scope: SidebarScope, in digest: ChatListDigest) -> String {
        switch scope {
        case .all: return String(localized: "All Chats")
        case .live: return String(localized: "Live Now")
        case .saved: return String(localized: "Saved")
        case .archived: return String(localized: "Archived")
        case .server(let id): return digest.servers.first { $0.id == id }?.name ?? id
        }
    }

    /// How many chats a scope holds where the side of the window counts them: the live ones, the saved ones, and the
    /// ones live on a machine.
    static func count(of scope: SidebarScope, in digest: ChatListDigest) -> Int? {
        switch scope {
        case .live: return digest.live
        case .saved: return SavedChatStore.all().count
        case .server(let id): return digest.servers.first { $0.id == id }?.live
        case .all, .archived: return nil
        }
    }

    static func symbol(of scope: SidebarScope, in digest: ChatListDigest) -> String {
        switch scope {
        case .all: return "bubble.left.and.bubble.right"
        case .live: return "dot.radiowaves.left.and.right"
        case .saved: return "bookmark"
        case .archived: return "archivebox"
        case .server(let id): return digest.servers.first { $0.id == id }.map { MachineMark.symbol(profileID: id, backend: $0.backend) } ?? "server.rack"
        }
    }
}

extension ChatListDigest {
    /// The digest of a listing that is not on screen, Home's on the phone, where the list column's own is never loaded.
    @MainActor
    init(listing model: SessionListViewModel, isLive: (SessionEntry) -> Bool) {
        self.init(
            entries: model.entries, servers: model.servers, unreachable: Set(model.unreachable),
            pins: SessionPinStore.all(), archived: ArchivedChatStore.keys(), isLive: isLive)
    }

    /// The digest of `entries`, with `pins` as the pin store keeps them, in order. A fleet runs to thousands of chats,
    /// so no row has a joined key built for it: the archive is asked by identity, and only a chat whose session is
    /// pinned somewhere is asked by its pin. A pinned chat that is live is working.
    init(
        entries: [SessionEntry], servers: [ConnectionProfile], unreachable: Set<String>, pins: [String],
        archived: Set<ArchivedChatStore.ChatKey>, isLive: (SessionEntry) -> Bool
    ) {
        let live = entries.filter(isLive)
        let pinnedSessions = Set(pins.compactMap { line in line.firstIndex(of: "/").map { String(line[line.index(after: $0)...]) } })
        var byPin: [String: SessionEntry] = [:]
        for entry in entries where pinnedSessions.contains(entry.session.id) {
            let key = SessionPinStore.key(entry.profileID, entry.session.id)
            if byPin[key] == nil { byPin[key] = entry }
        }
        self.init(
            servers: servers.map { profile in
                Server(
                    id: profile.id, name: profile.name, backend: profile.backend,
                    live: live.count { $0.profileID == profile.id }, unreachable: unreachable.contains(profile.id))
            },
            live: live.count,
            archived: archived.isEmpty
                ? 0 : entries.count { archived.contains(ArchivedChatStore.ChatKey(profileID: $0.profileID, sessionID: $0.session.id)) },
            pinned: pins.compactMap { key in
                byPin[key].map {
                    Pinned(
                        key: ChatSelection.key($0), title: $0.session.title, backend: $0.backendType,
                        activity: isLive($0) ? .working : nil, unread: false)
                }
            })
    }
}
