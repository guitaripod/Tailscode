import CodingAgentKit
import Foundation

/// What a peer chat is doing, as far as a glance goes. The order is the order its lead's lines stand
/// in on Home: what the person owes something first, then what is at work, then what is over.
public enum PeerStanding: Int, CaseIterable, Comparable, Hashable, Sendable {
    case waiting, failed, working, pending, done, offline

    public init(_ state: SessionRowState) {
        if state.needsYou {
            self = .waiting
        } else if state.isInFlight {
            self = .working
        } else if state.isPending {
            self = .pending
        } else {
            switch state {
            case .failed: self = .failed
            case .offline: self = .offline
            default: self = .done
            }
        }
    }

    public static func < (lhs: PeerStanding, rhs: PeerStanding) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The word a line says at its end.
    var note: String {
        switch self {
        case .waiting: return Localized.text("waits for you")
        case .failed: return Localized.text("failed")
        case .working: return Localized.text("working")
        case .pending: return Localized.text("pending")
        case .done: return Localized.text("done")
        case .offline: return Localized.text("offline")
        }
    }

    public var tone: ActivityTone {
        switch self {
        case .waiting: return .attention
        case .failed: return .danger
        case .working: return .live
        case .pending, .done, .offline: return .quiet
        }
    }

    /// How the light round its orb moves: it knocks while the person is waited for and breathes
    /// while there is work.
    public var motion: ActivityMotion {
        switch self {
        case .waiting: return .attention
        case .working: return .working
        case .failed, .pending, .done, .offline: return .still
        }
    }

    /// The state on its own, where every chat a foot counts is in it.
    var word: String {
        switch self {
        case .waiting: return Localized.text("Waits for you")
        case .failed: return Localized.text("Failed")
        case .working: return Localized.text("Working")
        case .pending: return Localized.text("Pending")
        case .done: return Localized.text("Done")
        case .offline: return Localized.text("Offline")
        }
    }

    func counted(_ count: Int) -> String {
        switch self {
        case .waiting: return Localized.text("%d need you", count)
        case .failed: return Localized.text("%d failed", count)
        case .working: return Localized.text("%d working", count)
        case .pending: return Localized.text("%d pending", count)
        case .done: return Localized.text("%d done", count)
        case .offline: return Localized.text("%d offline", count)
        }
    }
}

/// The fleet as Home files it (docs/model-swarm.md §8.1): the chats that stand in its bands, and the
/// peer chats each of them leads, which stand under it and never in a band of their own. A peer chat
/// whose lead is not here stays a chat like any other.
///
/// A lead is filed by what its peers do as well as by its own state: one whose peer waits for the
/// person is under NEEDS YOU, and one whose peer works is under WORKING, so neither is ever below
/// RECENT's foot or behind a shut band's heading that says nothing of it.
public struct HomePeers<Row: HomeRow>: Sendable {
    public let leads: [Row]
    private let under: [String: [Row]]
    /// The server each lead is drawn from. One listed by two servers holds its peers once.
    private let holders: [String: String]
    private let lifts: [String: SessionSection]

    public init(_ rows: [Row]) {
        guard rows.contains(where: { $0.entry.session.askedBy != nil }) else {
            leads = rows
            under = [:]
            holders = [:]
            lifts = [:]
            return
        }
        var servers: [String: String] = [:]
        for row in rows where row.entry.session.askedBy == nil && servers[row.entry.session.id] == nil {
            servers[row.entry.session.id] = row.entry.profileID
        }
        var leads: [Row] = []
        var under: [String: [Row]] = [:]
        var seen: Set<String> = []
        leads.reserveCapacity(rows.count)
        for row in rows {
            guard let lead = row.entry.session.askedBy?.sessionID, servers[lead] != nil else {
                leads.append(row)
                continue
            }
            guard seen.insert(row.entry.session.id).inserted else { continue }
            under[lead, default: []].append(row)
        }
        self.leads = leads
        self.under = under
        holders = servers.filter { under[$0.key] != nil }
        lifts = under.compactMapValues { peers in
            let standings = peers.map { PeerStanding($0.state) }
            if standings.contains(.waiting) { return .needsYou }
            return standings.contains(.working) ? .working : nil
        }
    }

    public func peers(of lead: SessionEntry) -> [Row] {
        guard holders[lead.session.id] == lead.profileID else { return [] }
        return under[lead.session.id] ?? []
    }

    /// The band a lead's peers put it in, nil where its own state decides.
    public func lift(_ lead: SessionEntry) -> SessionSection? {
        guard !lifts.isEmpty, let lift = lifts[lead.session.id], holders[lead.session.id] == lead.profileID
        else { return nil }
        return lift
    }
}

/// How many of a lead's peers a board draws as lines.
public enum PeerLineLimit {
    public static let lines = 3
}

/// A peer's mark on Home: an orb with one to seven stars, its number among its lead's peers in the
/// order they began, so a peer keeps its orb whatever its state does to the order of the lines. The
/// state is the orb itself: alight while there is work or a question, cracked by a failure, turned
/// to stone once it is over, and a bare ring before it begins or while its machine is away.
public struct PeerOrb: Hashable, Sendable {
    public static let most = 7

    public let star: Int
    public let standing: PeerStanding

    public init(star: Int, standing: PeerStanding) {
        self.star = star
        self.standing = standing
    }

    /// - Parameter place: the peer's place among its lead's, from nought. The eighth is a one again.
    init(place: Int, standing: PeerStanding) {
        self.init(star: place % Self.most + 1, standing: standing)
    }
}

/// One lead's peers as Home draws them: a line each for the ones worth a glance, and a foot that
/// counts the rest.
///
/// A line goes to every peer that waits for the person, whatever their number, and then, up to
/// ``PeerLineLimit/lines`` in all, to a failure nobody has read and to what is at work, the one that
/// began first leading so a line does not move while its peer works. Everything over is only
/// counted, a failure once it has been read among it. A foot never stands for a single peer: the
/// line it would hide is no taller than it.
public struct PeerLines<Row: HomeRow>: Equatable, Sendable {
    public let shown: [Row]
    /// The orb each line in ``shown`` wears, in the same order.
    public let orbs: [PeerOrb]
    public let foot: PeerFoot?

    public init?(_ peers: [Row], open: Bool = false) {
        guard !peers.isEmpty else { return nil }
        let begun = peers.sorted { lhs, rhs in
            let left = lhs.entry.session, right = rhs.entry.session
            return left.createdAt == right.createdAt ? left.id < right.id : left.createdAt < right.createdAt
        }
        let marked = begun.enumerated().map { place, row in
            (place: place, row: row, orb: PeerOrb(place: place, standing: PeerStanding(row.state)))
        }
        let ranked = marked.sorted {
            $0.orb.standing == $1.orb.standing ? $0.place < $1.place : $0.orb.standing < $1.orb.standing
        }
        var lines: [(row: Row, orb: PeerOrb)] = []
        var rest: [PeerOrb] = []
        for peer in ranked {
            if Self.earnsLine(peer.row, peer.orb.standing, after: lines.count) {
                lines.append((peer.row, peer.orb))
            } else {
                rest.append(peer.orb)
            }
        }
        guard rest.count > 1 else {
            shown = ranked.map(\.row)
            orbs = ranked.map(\.orb)
            foot = nil
            return
        }
        shown = open ? ranked.map(\.row) : lines.map(\.row)
        orbs = open ? ranked.map(\.orb) : lines.map(\.orb)
        foot = PeerFoot(orbs: rest, alone: lines.isEmpty, open: open)
    }

    private static func earnsLine(_ row: Row, _ standing: PeerStanding, after drawn: Int) -> Bool {
        switch standing {
        case .waiting: return true
        case .failed: return row.unread && drawn < PeerLineLimit.lines
        case .working, .pending: return drawn < PeerLineLimit.lines
        case .done, .offline: return false
        }
    }
}

/// The foot under a lead's lines: the orbs of the peers it stands for, and what they come to in
/// words, "2 working · 5 done", or "3 peers · Done" where no line stands above it. Pressed, it draws
/// them all, and pressed again it counts them.
public struct PeerFoot: Hashable, Sendable {
    public let orbs: [PeerOrb]
    /// Whether no line stands above it, so it has to say what it counts.
    public let alone: Bool
    public let open: Bool

    public var hidden: Int { orbs.count }

    public var counts: [PeerStanding: Int] {
        Dictionary(grouping: orbs, by: \.standing).mapValues(\.count)
    }

    public var title: String {
        if open { return Localized.text("Show fewer") }
        let kinds = counts.sorted { $0.key < $1.key }
        let counted = kinds.map { $0.key.counted($0.value) }
        if alone {
            return ([PeerReading.peers(hidden)] + (kinds.count == 1 ? [kinds[0].key.word] : counted))
                .joined(separator: " · ")
        }
        return counted.joined(separator: " · ")
    }

    /// What a screen reader is told: always of what, because it may not have heard the lines above.
    public var spoken: String {
        let counted = counts.sorted { $0.key < $1.key }.map { $0.key.counted($0.value) }
        return ([PeerReading.peers(hidden)] + counted).joined(separator: ", ")
    }
}

/// What one peer's line says: its orb, its title, its state in a word, and its machine when that is
/// not its lead's.
public struct HomePeerLine: Hashable, Sendable {
    public let title: String
    public let orb: PeerOrb
    public let state: SessionRowState
    public let machine: String?
    public let lead: String

    /// - Parameter title: the title as the client draws it.
    public init(peer: some HomeRow, orb: PeerOrb, title: String, lead: SessionEntry, leadTitle: String) {
        self.title = title
        self.state = peer.state
        self.orb = orb
        self.machine = peer.entry.profileID == lead.profileID ? nil : peer.entry.profileName
        self.lead = leadTitle
    }

    /// The state in a word, at the line's end.
    public var note: String { orb.standing.note }

    public var spoken: String {
        [
            title, state.activity?.spoken ?? orb.standing.word, machine.map { Localized.text("on %@", $0) },
            Localized.text("Peer of %@", lead),
        ].compactMap { $0 }.joined(separator: ", ")
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(title)
        hasher.combine(orb)
        hasher.combine(machine)
        hasher.combine(lead)
    }
}

/// What the leads' own servers say of the runs behind their peer chats.
///
/// A listing calls a peer that stopped for a permission working, and one that failed at rest, because
/// a server lists what a chat's process does and not how its run stands. The lead's server knows, so
/// Home asks it, and only it: of a lead with a peer at work, of one whose last answer left a run
/// open, and once of one whose peer moved within a day.
public struct PeerRunDesk: Equatable, Sendable {
    private var runs: [String: [String: PeerRun]] = [:]

    public init() {}

    static let recent: TimeInterval = 86_400

    /// The leads worth asking now, each by its row in the listing.
    public func leadsToAsk(_ entries: [SessionEntry], now: Date = Date()) -> [SessionEntry] {
        var due: Set<String> = []
        for entry in entries {
            guard let lead = entry.session.askedBy?.sessionID, !due.contains(lead) else { continue }
            let working = entry.session.isWorking || entry.session.backgroundWork != nil
            let open = runs[lead]?[entry.session.id].map { !$0.state.isSettled } ?? false
            let unheard = runs[lead] == nil && now.timeIntervalSince(entry.session.updatedAt) < Self.recent
            if working || open || unheard { due.insert(lead) }
        }
        guard !due.isEmpty else { return [] }
        return entries.filter { $0.session.askedBy == nil && due.remove($0.session.id) != nil }
    }

    /// Takes what one lead's server answered. A peer has one chat for all its runs, so its newest run
    /// is the one its chat stands for, and a question to one of the person's own chats is no peer's.
    public mutating func hear(_ agents: [SubagentSummary], of lead: String) {
        var heard: [String: PeerRun] = [:]
        for run in agents.compactMap(\.peer) where run.chat == nil {
            guard let session = run.sessionID else { continue }
            if let held = heard[session], held.startedAt > run.startedAt { continue }
            heard[session] = run
        }
        runs[lead] = heard
    }

    /// Lets go of leads the listing no longer has.
    public mutating func keep(_ entries: [SessionEntry]) {
        guard !runs.isEmpty else { return }
        let listed = Set(entries.map(\.session.id))
        runs = runs.filter { listed.contains($0.key) }
    }

    /// The runs as first-hand readings of their chats, under what this device watches itself. Work
    /// and an ordinary ending are left to the listing, which is newer than the last answer.
    public func presence(under watched: [String: SessionPresence]) -> [String: SessionPresence] {
        var out = watched
        for (session, run) in runs.values.joined() where out[session] == nil {
            switch run.state {
            case .waitsForPerson: out[session] = .awaitingApproval
            case .failed: out[session] = .failed
            case .starting, .waitingForMachine, .waitingForChange, .waitingForTurn, .checking:
                out[session] = .running(nil)
            case .working, .done, .stopped: break
            }
        }
        return out
    }

    /// What each waiting peer asks, for a chat this device does not stream itself.
    public var asks: [String: ApprovalAsk] {
        var asks: [String: ApprovalAsk] = [:]
        for (session, run) in runs.values.joined() where run.state == .waitsForPerson {
            guard let ask = run.asks?.first else { continue }
            asks[session] = ask.question == true
                ? ApprovalAsk(lead: ask.title)
                : ApprovalAsk(
                    lead: ask.tool?.lowercased() == "bash"
                        ? Localized.text("Wants to run") : Localized.text("Wants to use"),
                    object: ask.title)
        }
        return asks
    }
}
