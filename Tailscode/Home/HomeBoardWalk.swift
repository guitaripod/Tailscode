import CodingAgentKit
import Foundation
import TailscodeCore

/// Everything Home's board decides by walking the whole fleet: which chats are kept, what each one
/// is, the words the list shares, the bands, the status sentence, the saved cards and whether
/// anything is news. A fleet that has been used for months lists two thousand chats, and walking
/// them was most of every rebuild — twelve to sixteen milliseconds of the main thread on an
/// iPhone Air, once or twice a second while a few agents worked, each one a dropped frame. It is
/// read from values alone, so a rebuild the listing asked for works it out away from the main
/// thread and the screen only draws what it found.
struct HomeBoardWalk: Sendable {
    struct Input: Sendable {
        let entries: [SessionEntry]
        let unreachable: [String]
        let archived: Set<ArchivedChatStore.ChatKey>
        let pins: Set<String>
        let unread: @Sendable (String, Date) -> Bool
        /// Which reading of the stores the archive, pins, read marks and bookmarks came from.
        let readings: Int
        let presence: [String: SessionPresence]
        let saved: [SavedChat]
        let serverIDs: Set<String>
        let limits: HomeBandLimits
        let hasLoadedOnce: Bool
        let notices: Int
        let status: StatusInput?
        let dress: Dress

        func reaching(_ limits: HomeBandLimits) -> Input {
            Input(
                entries: entries, unreachable: unreachable, archived: archived, pins: pins, unread: unread,
                readings: readings, presence: presence, saved: saved, serverIDs: serverIDs, limits: limits,
                hasLoadedOnce: hasLoadedOnce, notices: notices, status: status, dress: dress)
        }
    }

    /// What the cards say besides their rows. Wording a card reads the names of its model, its
    /// server and its master, a tenth of a millisecond each, and a board reached to its foot holds
    /// hundreds.
    struct Dress: Sendable {
        let observedAt: [String: Date]
        let asks: [String: ApprovalAsk]
        let missed: [String: MissedActivity.Reason]
        let preset: ChatRowPreset
        let masters: MasterBoard
        /// The bands that draw no rows: the shut ones, and every one beside a chat list.
        let shut: Set<SessionSection>
        /// The leads whose every peer is drawn, by their key.
        let openPeers: Set<String>
    }

    /// What the status sentence reads besides the rows, present only when the board shows one.
    struct StatusInput: Sendable {
        let offline: [String]
        let quotas: [UsageQuota]
        let board: QuotaBoardPreferences
        let trail: QuotaTrail?
    }

    let isEmpty: Bool
    let vocabulary: ChatListVocabulary
    let bands: [HomeBoard.Band<HomeRowSeed>]
    /// The cards of every band that draws its rows, worded.
    let cards: [SessionSection: [ChatRowCard]]
    let saved: [SavedCard]
    /// What stands under each card that leads peers, by its key.
    let peers: [String: HomePeerGroup]
    /// The peers that wait for the person, for a board that draws questions and no bands.
    let waitingPeers: [HomeRowSeed]
    let status: HomeStatus?
    let hasNews: Bool

    /// What a walk works out from the fleet before the board's limits come in: every kept chat as a
    /// seed, the ones that lead (a peer chat stands under its lead and never in a band of its own),
    /// the words the list shares and whether anything is news. The screen keeps the last one, so a press that moves only a limit or a fold (a band's foot, a heading) draws its bands from
    /// it instead of walking two thousand chats again on the main thread, under the finger that
    /// pressed.
    struct Base: Sendable {
        let key: Key
        let seeds: [HomeRowSeed]
        let peers: HomePeers<HomeRowSeed>
        let vocabulary: ChatListVocabulary
        let hasNews: Bool
    }

    /// Everything a base is made from, so a base is used again only for exactly these. The listing
    /// compares by its storage first, so an unchanged one costs nothing to compare.
    struct Key: Equatable, Sendable {
        let entries: [SessionEntry]
        let unreachable: [String]
        let readings: Int
        let presence: [String: SessionPresence]
        let serverIDs: Set<String>
        let hasLoadedOnce: Bool
        let notices: Int

        init(_ input: Input) {
            entries = input.entries
            unreachable = input.unreachable
            readings = input.readings
            presence = input.presence
            serverIDs = input.serverIDs
            hasLoadedOnce = input.hasLoadedOnce
            notices = input.notices
        }
    }

    /// The walk, on whatever thread asks, from `kept` when it was made from the same fleet. A
    /// rebuild the listing asked for calls ``away(_:reusing:)``.
    static func make(_ input: Input, reusing kept: Base? = nil) -> (walk: HomeBoardWalk, base: Base) {
        let fleet = Key(input)
        let base = kept.flatMap { $0.key == fleet ? $0 : nil } ?? walkFleet(input, key: fleet)
        let seeds = base.seeds
        let saved = savedPicks(seeds: seeds, peers: base.peers, input: input)
        let savedKeys = Set(saved.map { key($0.chat.profileID, $0.chat.sessionID) })
        let leads = base.peers.leads
        let bands = HomeBoard.bands(
            rows: savedKeys.isEmpty
                ? leads : leads.filter { !savedKeys.contains(key($0.entry.profileID, $0.entry.session.id)) },
            limits: input.limits, peers: base.peers)
        let status = input.status.map {
            HomeStatus.reading(
                rows: seeds, offline: $0.offline,
                range: RangeHome.line(quotas: $0.quotas, board: $0.board, trail: $0.trail))
        }
        let walk = HomeBoardWalk(
            isEmpty: seeds.isEmpty, vocabulary: base.vocabulary, bands: bands,
            cards: cards(bands, vocabulary: base.vocabulary, dress: input.dress), saved: saved,
            peers: groups(under: bands, saved: saved, base: base, dress: input.dress),
            waitingPeers: leads.filter { base.peers.lift($0.entry) == .needsYou }
                .flatMap { base.peers.peers(of: $0.entry).filter(\.state.needsYou) },
            status: status, hasNews: base.hasNews)
        return (walk, base)
    }

    private static func cards(
        _ bands: [HomeBoard.Band<HomeRowSeed>], vocabulary: ChatListVocabulary, dress: Dress
    ) -> [SessionSection: [ChatRowCard]] {
        let now = Date()
        var cards: [SessionSection: [ChatRowCard]] = [:]
        for band in bands where !dress.shut.contains(band.section) {
            cards[band.section] = band.rows.map { seed in
                let id = seed.entry.session.id
                let row = SessionRowModel(seed: seed, observedAt: dress.observedAt[seed.entry.profileID], now: now)
                return ChatRowCard(
                    row: row,
                    facts: ChatRowFacts(
                        row: row, vocabulary: vocabulary, ask: dress.asks[id], missed: dress.missed[id],
                        section: band.section, preset: dress.preset, masters: dress.masters),
                    band: band.section)
            }
        }
        return cards
    }

    /// The lines under every drawn card that leads peers: the cards of the bands that are open, and
    /// the saved ones, whose rows are bookmarks and whose leads stand in no band.
    private static func groups(
        under bands: [HomeBoard.Band<HomeRowSeed>], saved: [SavedCard], base: Base, dress: Dress
    ) -> [String: HomePeerGroup] {
        guard base.peers.leads.count < base.seeds.count else { return [:] }
        var groups: [String: HomePeerGroup] = [:]
        for band in bands where !dress.shut.contains(band.section) {
            for seed in band.rows {
                let peers = base.peers.peers(of: seed.entry)
                groups[key(seed.entry)] = group(peers, under: seed.entry, band: band.section, dress: dress)
            }
        }
        guard !saved.isEmpty, !dress.shut.contains(.saved) else { return groups }
        let picked = Set(saved.map { key($0.chat.profileID, $0.chat.sessionID) })
        for lead in base.peers.leads where picked.contains(key(lead.entry)) {
            let peers = base.peers.peers(of: lead.entry)
            groups[key(lead.entry)] = group(peers, under: lead.entry, band: .saved, dress: dress)
        }
        return groups
    }

    private static func group(
        _ peers: [HomeRowSeed], under lead: SessionEntry, band: SessionSection, dress: Dress
    ) -> HomePeerGroup? {
        let leadKey = key(lead)
        guard !peers.isEmpty else { return nil }
        let open = dress.openPeers.contains(leadKey)
        let lines = PeerLines(peers, open: open)
        let now = Date()
        let leadTitle = SessionListViewController.displayTitle(lead.session.title)
        return HomePeerGroup(
            lines: (lines?.shown ?? []).enumerated().map { place, seed in
                let row = SessionRowModel(seed: seed, observedAt: dress.observedAt[seed.entry.profileID], now: now)
                return HomePeerCard(
                    row: row,
                    facts: HomePeerLine(
                        peer: seed, title: SessionListViewController.displayTitle(row.title), lead: lead,
                        leadTitle: leadTitle),
                    band: band, closes: lines?.foot == nil && place + 1 == lines?.shown.count)
            },
            foot: lines?.foot.map { HomePeerFootCard(lead: leadKey, foot: $0, band: band) },
            offer: lines?.foot?.open == true
                ? PeerReading.hidePeers
                : (lines?.shown.count ?? 0) < peers.count ? PeerReading.showPeers(peers.count) : nil)
    }

    private static func walkFleet(_ input: Input, key fleet: Key) -> Base {
        let pins = PinLookup(input.pins)
        let peers = PeerArchive(input.archived)
        let seeds = input.entries
            .filter {
                !input.archived.contains(
                    ArchivedChatStore.ChatKey(profileID: $0.profileID, sessionID: $0.session.id))
                    && !peers.followsLead($0.session)
            }
            .map { entry in
                HomeRowSeed(
                    entry: entry, unreachable: input.unreachable.contains(entry.profileID),
                    unread: input.unread(entry.session.id, entry.session.updatedAt), saved: false,
                    pinned: pins.holds(entry.profileID, entry.session.id),
                    presence: input.presence[entry.session.id] ?? .unobserved)
            }
        let sweep = ReadSweep.reading(
            entries: input.entries, saved: input.saved, presence: input.presence,
            unreachable: Set(input.unreachable), notices: input.notices, isUnread: input.unread)
        return Base(
            key: fleet, seeds: seeds, peers: HomePeers(seeds),
            vocabulary: ChatListVocabulary(rows: seeds), hasNews: !sweep.isEmpty)
    }

    /// The walk on the cooperative pool, never on the main actor.
    @concurrent
    static func away(_ input: Input, reusing kept: Base? = nil) async -> (
        walk: HomeBoardWalk, base: Base, spent: TimeInterval
    ) {
        let began = threadTime()
        let made = make(input, reusing: kept)
        return (made.walk, made.base, threadTime() - began)
    }

    /// The bookmarks Home shows: openable, not already on the board as a working, pending or pinned chat
    /// or as one whose peers put it higher, and no more than the saved band holds.
    private static func savedPicks(
        seeds: [HomeRowSeed], peers: HomePeers<HomeRowSeed>, input: Input
    ) -> [SavedCard] {
        guard !input.saved.isEmpty else { return [] }
        let listed = Set(input.entries.map { key($0.profileID, $0.session.id) })
        let kept = Set(
            seeds.filter { $0.state.isInFlight || $0.state.isPending || $0.pinned || peers.lift($0.entry) != nil }
                .map { key($0.entry) })
        return Array(
            input.saved.lazy
                .filter { isOpenable($0, input: input, listed: listed) }
                .filter { !kept.contains(key($0.profileID, $0.sessionID)) }
                .prefix(input.limits.saved)
                .map { SavedCard(chat: $0, unread: input.unread($0.sessionID, $0.updatedAt)) })
    }

    /// Home lists a saved chat only while it is something you can actually open. A bookmark whose
    /// conversation was deleted, or whose server was disconnected, is a tidying-up job for the
    /// Saved screen, not a launch pad.
    private static func isOpenable(_ chat: SavedChat, input: Input, listed: Set<String>) -> Bool {
        guard input.serverIDs.contains(chat.profileID) else { return false }
        if listed.contains(key(chat.profileID, chat.sessionID)) { return true }
        return !input.hasLoadedOnce || input.unreachable.contains(chat.profileID)
    }

    static func key(_ entry: SessionEntry) -> String { key(entry.profileID, entry.session.id) }

    static func key(_ profileID: String, _ sessionID: String) -> String {
        "\(profileID)\u{1}\(sessionID)"
    }

    /// The CPU time the calling thread has used, so a walk away from the main thread can still say
    /// what it cost.
    private static func threadTime() -> TimeInterval {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000
    }
}

/// The pins as a lookup a walk of two thousand chats can ask without making a key for each one:
/// a chat is a candidate only when its id is what a pin ends in, and only a candidate's key is
/// made and looked up.
private struct PinLookup {
    private let keys: Set<String>
    private let tails: Set<String>

    init(_ keys: Set<String>) {
        self.keys = keys
        var tails = Set<String>()
        for key in keys {
            var rest = Substring(key)
            while let slash = rest.firstIndex(of: "/") {
                rest = rest[rest.index(after: slash)...]
                tails.insert(String(rest))
            }
        }
        self.tails = tails
    }

    func holds(_ profileID: String, _ sessionID: String) -> Bool {
        guard !keys.isEmpty, tails.contains(sessionID) else { return false }
        return keys.contains(SessionPinStore.key(profileID, sessionID))
    }
}
