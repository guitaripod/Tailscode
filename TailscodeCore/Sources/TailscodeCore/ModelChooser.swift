import CodingAgentKit
import Foundation

/// The one model list in the app: every server's catalog, one machine at a time, folded into
/// families, searched by one query and walked by one set of keys. Toolkit-free so the phone, GTK
/// and AppKit render the same decision rather than three lists that drifted apart.
///
/// The shape of the answer is the point. First the machine, as a tab, because which machine runs
/// a model is a different kind of question from which model — and a list that answers both at once
/// answers neither. Then, for that machine, what is yours before what exists: the model this chat
/// runs, the ones you starred, the ones you reached for, in one short section rather than three;
/// then what runs on the machine's own hardware, which is a class of its own; then the families.
/// A row is a name, and under it only what settles which model this is. What a row wears is what
/// would stop a send — a used-up window — or what the whole catalog does not share.
public struct ModelChooser: Sendable, Equatable {
    public static let recentLimit = 8
    /// How many of your own the Yours section holds before it stops being short.
    public static let yoursLimit = 8

    public let candidates: [ModelCandidate]
    public let sources: [ModelSource]
    /// Every server's catalog read once, so dressing a row asks it rather than walks it.
    let catalogIndex: ModelCatalogIndex
    /// Every name's place in alphabetical order, so a sort compares numbers.
    let alphabet: [String: Int]
    public let allowsServerDefault: Bool
    public let selected: ModelSelection?
    /// Which facts this catalog is worth wearing, decided once over the whole of it.
    public let policy: ModelFactPolicy
    /// Every machine in the fleet, the one the chooser opened from first. One entry when there is
    /// one machine; a client draws the strip only past that, since a tab bar with one tab is chrome
    /// pretending to be a control.
    public let machines: [ModelMachine]
    let recents: [ModelSelection]
    var favorites: [ModelSelection]
    var favoriteKeys: Set<String>
    /// Whether a row has to name who runs it. One provider behind the whole catalog is a fact
    /// about the server, said once at the top, not a word repeated under two hundred names.
    let showsProviders: Bool
    /// The agents that reach their models through more than one provider of their own, by id.
    /// Only their rows name the gate: one gate behind a whole agent is said by nobody.
    let gatedAgents: Set<String>
    /// One wall per candidate that has one, worked out once: a used-up window does not change
    /// while a list is open, and a search that re-ranks two hundred rows per keystroke must not
    /// re-read every gauge to draw them.
    let walls: [String: QuotaExhaustion]
    /// Which ways into each catalog this person uses, settled once when the list opens.
    let reach: ModelReachReading
    /// The explicit pairs pinned on this device, for the stars and, when shown, the Pinned section.
    var pins: [ModelPreset]
    /// Whether the pinned pairs are listed as rows of their own, ahead of Yours.
    private let showsPairs: Bool
    /// The level the chooser was opened with, which every row reads its own level from.
    public private(set) var aim: ChooserAim?
    /// The models each server published lately on a line the person uses, by profile id, read
    /// once when the list opens (`ModelNews`).
    let arrivals: [String: [String]]
    /// What OpenRouter's catalog and week say about the models on show, read once when the list
    /// opens (`ModelIntelDesk`).
    var intelReading: ModelIntelReading
    /// Every model this person has reached for, by selection: what the world's facts never
    /// suggest, because they already know it.
    let intelUsed: Set<String>

    /// Past this many hosted models a family heading opens rather than scrolls, and the list
    /// arrives shut except for what you are on and what you reach for. Under it, a closed heading
    /// would be a press standing between a person and a list they could already see whole.
    public static let foldFrom = 24

    /// Whether the suggestion stands beside the list, on a surface wide enough for the week's own
    /// column, instead of leading the list as its first row.
    public private(set) var lookInRail = false
    /// The model the shown machine's list suggests, dressed like any row, wherever it is shown.
    public private(set) var suggestion: ModelChooserRow?

    public private(set) var query = ""
    /// The machine whose catalog is showing, by profile id.
    public private(set) var machine = ""
    /// The door the list is narrowed to, by provider id; `nil` is every door the machine has.
    public private(set) var door: String?
    /// Whether the chosen door is a gate inside an agent, settled once per rebuild: asking
    /// ``shownDoor`` counts every door of the machine, and a row asked it for every row.
    private(set) var doorIsGate = false
    public internal(set) var cursor = 0
    public private(set) var expanded: Set<String> = []
    public private(set) var collapsed: Set<String> = []
    public private(set) var sections: [ModelChooserSection] = []
    public private(set) var rows: [ModelChooserRow] = []
    /// How many models on this machine answered the query, for the header's count.
    var matched = 0
    /// How many answered it on other machines, listed under their own heading.
    var elsewhereMatched = 0
    /// The models on show that a newer one on the same line has replaced, by candidate id, read
    /// once per rebuild: a list puts them away and a search ranks them under what replaced them.
    var retired: Set<String> = []
    /// What dressing rows has already worked out, carried from one rebuild to the next.
    var rowMemo = RowMemo()
    /// How many are held behind shut headings, so the header band can offer to open them.
    public private(set) var hidden = 0

    /// One server's list — the shape every screen that only ever meant this machine still asks for.
    public init(
        models: [ModelInfo], selected: ModelSelection?, allowsServerDefault: Bool = true,
        recents: [ModelSelection] = RecentModelsStore.all(), quotas: [UsageQuota] = [],
        isReachable: Bool? = nil
    ) {
        self.init(
            sources: [
                ModelSource(
                    profileID: "", name: "", backend: .claudeCode, models: models, isCurrent: true,
                    allowsServerDefault: allowsServerDefault, acceptsAnyModelID: false,
                    isReachable: isReachable)
            ], selected: selected, recents: recents, quotas: quotas)
    }

    /// Every server you have, one tab each. The machine a model runs on is the first choice rather
    /// than a badge on every row, and the pick that comes back says which machine it meant.
    ///
    /// `quotas` are the walls the account is up against, already narrowed to the backend's provider
    /// family by the caller that knows which one it opened — the chooser marks a model spent, it
    /// does not decide whose account a machine spends from.
    ///
    /// A wall is a fact about the *account*, not about the machine that would send the request, so
    /// it marks every row the same provider bills wherever that row is listed. Two machines signed
    /// into one Claude plan share one weekly window; leaving the copy on the other machine unmarked
    /// said the opposite, and a list that contradicts itself between two rows of the same model is
    /// worse than one that overstates a wall by a machine.
    public init(
        sources: [ModelSource], selected: ModelSelection?,
        recents: [ModelSelection] = RecentModelsStore.all(),
        favorites: [ModelSelection] = ModelFavoritesStore.all(), quotas: [UsageQuota] = [],
        showsPairs: Bool = false, pins: [ModelPreset] = ModelPresetStore.explicit(),
        aim: ChooserAim? = nil, intel: ModelIntelBook? = ModelIntelDesk.shared.book(),
        uses: [String: [String: ModelRouteUse]]? = nil, intelDesk: ModelIntelDesk = .shared,
        reached: Set<ModelSelection> = []
    ) {
        self.pins = pins.filter { $0.effort != .keep }
        self.showsPairs = showsPairs
        self.aim = aim
        let ordered = sources.sorted { lhs, rhs in lhs.isCurrent && !rhs.isCurrent }
        let selected = selected ?? ordered.first { $0.isCurrent }?.onlyModel
        self.sources = ordered
        let remembered = favorites + recents
        let facts = CatalogShelves.shared.facts(for: ordered)
        self.catalogIndex = facts.index
        self.alphabet = facts.alphabet
        self.gatedAgents = facts.gatedAgents
        let candidates = ordered.flatMap {
            Self.fold(source: $0, preferred: selected, remembered: remembered)
        }
        self.candidates = candidates
        self.selected = selected
        self.allowsServerDefault = ordered.first { $0.isCurrent }?.allowsServerDefault ?? false
        self.recents = recents
        self.favorites = favorites
        self.favoriteKeys = Set(favorites.map(\.rawValue))
        let walls = Self.walls(for: candidates, quotas: quotas)
        self.walls = walls
        let reach = reached.isEmpty
            ? .everything
            : ModelReachReading(
                candidates: candidates,
                reached: reached.union(recents + favorites + pins.map(\.selection))
                    .union(selected.map { [$0] } ?? []))
        self.reach = reach
        self.policy = .over(candidates)
        self.showsProviders = Set(candidates.flatMap { $0.offers.map(\.providerID) }).count > 1
        self.machines = Self.machines(for: ordered, candidates: reach.offered(candidates, walls: walls))
        self.machine = machines.first?.profileID ?? ""
        self.arrivals = Dictionary(grouping: ModelNews.items().filter { $0.kind == .arrived }, by: \.profileID)
            .mapValues { $0.map(\.selection.rawValue) }
        var used = Set((uses ?? (intel == nil ? [:] : ModelRouteLedger.all())).keys)
        used.formUnion((recents + favorites + pins.map(\.selection)).map(\.rawValue))
        if let selected { used.insert(selected.rawValue) }
        self.intelUsed = used
        self.intelReading = ModelIntelReading.read(
            candidates: candidates, book: intel, used: used, desk: intelDesk, now: Date())
        self.collapsed = shutOnArrival()
        rebuild()
        cursor = rows.firstIndex { $0.isSelected } ?? 0
    }

    private static func machines(
        for sources: [ModelSource], candidates: [ModelCandidate]
    ) -> [ModelMachine] {
        sources.map { source in
            let mine = candidates.filter { $0.profileID == source.profileID }
            return ModelMachine(
                profileID: source.profileID, title: source.title, backend: source.backend,
                count: mine.count, localCount: mine.filter(\.isLocal).count,
                isCurrent: source.isCurrent, isReachable: source.isReachable)
        }
    }

    /// Which headings a big catalog opens on. Everything folds except the family the chat is
    /// already running from — you arrive next to what you have, not at the top of an alphabet.
    /// The earlier versions arrive shut whatever the chat runs, and so does a long list of the
    /// machine's own models unless the chat is on one of them.
    static func shutOnArrival(
        candidates: [ModelCandidate], selected: ModelSelection?
    ) -> Set<String> {
        let hosted = candidates.filter { !$0.isLocal }
        guard hosted.count > foldFrom else { return [] }
        let running = selected.flatMap { pick in candidates.first { $0.carries(pick) } }
        var shut = Set(hosted.map(\.family.key)).union([earlierID])
        if let running, !running.isLocal { shut.remove(running.family.key) }
        if candidates.filter(\.isLocal).count > localFoldFrom, running?.isLocal != true {
            shut.insert(localID)
        }
        return shut
    }

    /// Past this many, the machine's own models are a heading to open like any other.
    static let localFoldFrom = 8
    static let localID = "·local"
    static let earlierID = "·earlier"

    static func gatedAgents(in offers: [ModelOffer]) -> Set<String> {
        var gates: [String: Set<String>] = [:]
        for offer in offers {
            guard let gate = offer.gate else { continue }
            gates[offer.providerID, default: []].insert(gate.id)
        }
        return Set(gates.filter { $0.value.count > 1 }.keys)
    }

    private static func walls(
        for candidates: [ModelCandidate], quotas: [UsageQuota]
    ) -> [String: QuotaExhaustion] {
        let quotas = QuotaSurface.standing(in: quotas)
        guard !quotas.isEmpty else { return [:] }
        var found: [String: QuotaExhaustion] = [:]
        for candidate in candidates {
            for offer in candidate.offers {
                let key = offer.selection.rawValue
                guard found[key] == nil else { continue }
                guard let hit = wall(for: offer, named: candidate.name, quotas: quotas) else {
                    continue
                }
                found[key] = hit
            }
        }
        return found
    }

    /// The used-up window in front of one model, for the pill's shortlist — the same reading the
    /// full chooser draws, so a menu and the list behind it never disagree about what is spent.
    /// Only walls whose provider actually bills the door a pick would take count: a Go wall is
    /// not a fact about a row that would send through xAI, whatever their fractions.
    public static func wall(
        for candidate: ModelCandidate, quotas: [UsageQuota]
    ) -> QuotaExhaustion? {
        wall(for: candidate.primary, named: candidate.name, quotas: quotas)
    }

    /// The wall on one door of a folded model — what a nested alternate wears.
    public static func wall(
        for offer: ModelOffer, named name: String?, quotas: [UsageQuota]
    ) -> QuotaExhaustion? {
        let billers = quotas.filter { QuotaBinding.bills($0, offer: offer, named: name) }
        guard !billers.isEmpty else { return nil }
        return QuotaSurface.hottestExhausted(
            in: billers, model: offer.model.id, named: name)
    }

    public var isEmpty: Bool { candidates.isEmpty }

    /// The server the chooser was opened from.
    var current: ModelSource? { sources.first { $0.isCurrent } }

    /// The server whose tab is showing.
    var shown: ModelSource? { sources.first { $0.profileID == machine } }

    /// The tab that is showing, whole.
    public var shownMachine: ModelMachine? { machines.first { $0.profileID == machine } }

    /// Where the strip's highlight sits.
    public var machineIndex: Int { machines.firstIndex { $0.profileID == machine } ?? 0 }

    /// Whether a strip is worth drawing at all.
    public var showsMachines: Bool { machines.count > 1 }

    /// Every model on the shown machine, whatever door it comes through.
    var wholeMachine: [ModelCandidate] { candidates.filter { $0.profileID == machine } }

    /// The shown machine's models, narrowed to the chosen door: a candidate keeps only what that
    /// door offers, so the row names one door and a pick goes through it. An agent is a door
    /// with gates of its own, and a model keeps every one of them.
    var onShownMachine: [ModelCandidate] {
        guard let door else { return wholeMachine }
        return wholeMachine.compactMap { candidate in
            let offers = ModelDoor.offers(of: candidate, through: door)
            return offers.isEmpty ? nil : candidate.offering(offers)
        }
    }

    /// The doors the shown machine has, biggest first — one chip each, drawn only past one door,
    /// because a filter with one answer is chrome pretending to be a control.
    public var doors: [ModelDoor] { ModelDoor.counted(in: offered(wholeMachine)) }

    /// What the strip's every-door chip counts: the shown machine's models, each once. The doors'
    /// own counts add up to more — a model two doors both reach is in each — and a chip that read
    /// 20 over a tab that read 18 would be two numbers for one list.
    public var allDoorsCount: Int { offered(wholeMachine).count }

    public var showsDoors: Bool { doors.count > 1 }

    /// The door showing, whole.
    public var shownDoor: ModelDoor? { doors.first { $0.providerID == door } }

    /// Where a door strip's highlight sits: 0 is every door, then the doors in `doors` order.
    public var doorIndex: Int { doors.firstIndex { $0.providerID == door }.map { $0 + 1 } ?? 0 }

    /// Narrows the list to one door, or opens it to every door with `nil`. A door is a fact about
    /// the shown machine, so a tab change lets it go.
    @discardableResult
    public mutating func setDoor(_ providerID: String?) -> Bool {
        guard providerID != door else { return false }
        if let providerID {
            guard doors.contains(where: { $0.providerID == providerID }) else { return false }
        }
        door = providerID
        expanded.removeAll()
        collapsed = shutOnArrival()
        rebuild()
        cursor = rows.firstIndex { $0.isSelected } ?? 0
        return true
    }

    public var focused: ModelChooserRow? {
        rows.indices.contains(cursor) ? rows[cursor] : nil
    }

    public mutating func search(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed != query else { return }
        query = trimmed
        if !trimmed.isEmpty { expanded.removeAll() }
        rebuild()
        cursor = rows.isEmpty ? 0 : min(cursor, rows.count - 1)
        if !trimmed.isEmpty { cursor = 0 }
    }

    /// Shows another machine's catalog. The cursor lands on whatever that machine already runs
    /// for this chat, else at the top: a tab is a new question, and its answer starts at its first
    /// line. The query stays — a person who typed "sonnet" and switched machines is still asking
    /// about sonnet.
    @discardableResult
    public mutating func setMachine(_ profileID: String) -> Bool {
        guard profileID != machine, machines.contains(where: { $0.profileID == profileID }) else {
            return false
        }
        machine = profileID
        door = nil
        expanded.removeAll()
        collapsed = shutOnArrival()
        rebuild()
        cursor = rows.firstIndex { $0.isSelected } ?? 0
        return true
    }

    /// Shows the machine a chat with the device's own model is handed to: the first whose agents can
    /// be reached, or the first there is when none is known to answer.
    @discardableResult
    public mutating func showAgents() -> Bool {
        let servers = machines.filter { $0.profileID != DeviceChat.profileID }
        guard let machine = servers.first(where: { $0.isReachable != false }) ?? servers.first else { return false }
        return setMachine(machine.profileID)
    }

    public mutating func focus(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        cursor = index
    }

    public mutating func move(by delta: Int) {
        guard !rows.isEmpty else { return }
        cursor = max(0, min(rows.count - 1, cursor + delta))
    }

    /// Reveals or hides the other providers under the focused candidate. Answers whether anything
    /// happened, so a client can let the key mean what it usually means when it did not.
    @discardableResult
    public mutating func setExpanded(_ shown: Bool, at index: Int? = nil) -> Bool {
        let target = index ?? cursor
        guard let row = rows.indices.contains(target) ? rows[target] : nil, row.pair == nil else {
            return false
        }
        let candidate: ModelCandidate
        switch row.kind {
        case .candidate(let value) where value.offers.count > 1: candidate = value
        case .alternate(let value, _): candidate = value
        default: return false
        }
        let anchor = candidate.id
        let section = row.sectionID
        guard expanded.contains(anchor) != shown else { return false }
        if shown {
            expanded.insert(anchor)
        } else {
            expanded.remove(anchor)
        }
        rebuild()
        cursor =
            rows.firstIndex { $0.anchor == anchor && $0.sectionID == section }
            ?? min(target, max(0, rows.count - 1))
        return true
    }

    /// Applies a keystroke. Answers what the client must act on and whether the key was the
    /// chooser's at all — an unclaimed key goes on to the app's own table.
    public mutating func handle(
        _ command: ModelChooserCommand
    ) -> (handled: Bool, pick: ModelPick?, dismissed: Bool) {
        switch command {
        case .up:
            move(by: -1)
            return (true, nil, false)
        case .down:
            move(by: 1)
            return (true, nil, false)
        case .top:
            cursor = 0
            return (true, nil, false)
        case .bottom:
            cursor = max(0, rows.count - 1)
            return (true, nil, false)
        case .expand:
            if setExpanded(true) { return (true, nil, false) }
            guard let section = focused?.sectionID else { return (false, nil, false) }
            return (setCollapsed(false, section: section), nil, false)
        case .collapse:
            if setExpanded(false) { return (true, nil, false) }
            guard let section = focused?.sectionID else { return (false, nil, false) }
            return (setCollapsed(true, section: section), nil, false)
        case .expandAll:
            return (setAllCollapsed(false), nil, false)
        case .collapseAll:
            return (setAllCollapsed(true), nil, false)
        case .machine(let index):
            guard showsMachines, machines.indices.contains(index) else {
                return (false, nil, false)
            }
            return (setMachine(machines[index].profileID), nil, false)
        case .door(let index):
            guard showsDoors else { return (false, nil, false) }
            guard let index else { return (setDoor(nil), nil, false) }
            guard doors.indices.contains(index) else { return (false, nil, false) }
            return (setDoor(doors[index].providerID), nil, false)
        case .activate:
            guard let row = focused else { return (true, nil, false) }
            return (true, row.pick, false)
        case .dismiss:
            return (true, nil, true)
        }
    }

    private static let left: UInt32 = 0xFF51
    private static let right: UInt32 = 0xFF53
    private static let pageUp: UInt32 = 0xFF55
    private static let pageDown: UInt32 = 0xFF56

    /// Only the keys a list owns while something else is being typed into. Every client puts a
    /// search field at the top of this chooser, so letters, space and the bare arrows that move a
    /// caret all belong to the field: walking is ↑↓, and opening a row onto its other providers is
    /// ⌃→, which no text field wants.
    public static func command(for chord: KeyChord) -> ModelChooserCommand? {
        if chord.control {
            switch chord.keyval {
            case right: return chord.shift ? .expandAll : .expand
            case left: return chord.shift ? .collapseAll : .collapse
            default: break
            }
            if let digit = Keymap.digit(chord.keyval), digit > 0 { return .machine(digit - 1) }
            switch Keymap.scalar(chord.keyval) {
            case "n": return .down
            case "p": return .up
            default: return nil
            }
        }
        guard !chord.alt else {
            guard let digit = Keymap.digit(chord.keyval) else { return nil }
            return .door(digit == 0 ? nil : digit - 1)
        }
        switch chord.keyval {
        case Keymap.up: return .up
        case Keymap.down: return .down
        case Keymap.enter: return .activate
        case Keymap.escape: return .dismiss
        case pageUp: return .top
        case pageDown: return .bottom
        default: return nil
        }
    }

    mutating func rebuild() {
        var sections: [ModelChooserSection] = []
        var hiding = 0
        doorIsGate = door != nil && shownDoor?.gate != nil
        let whole = onShownMachine
        let inUse = offered(whole)
        let mine = query.isEmpty ? inUse : whole
        var memo = rowMemo
        retired = memo.retired(machine: machine, door: door, kept: pinnedKeys) { superseded(in: inUse) }
        let onlyFree = asksOnlyForFree ? freeSection(in: whole, whole: true) : []
        let matches = onlyFree.isEmpty ? self.matches(in: mine) : []
        matched = onlyFree.first?.count ?? matches.count
        sections += onlyFree
        if query.isEmpty {
            let paired = showsPairs ? pinnedSection(in: mine) : []
            let covered = Set(paired.flatMap(\.rows).compactMap { row -> String? in
                if case .candidate(let candidate) = row.kind { return candidate.id }
                return nil
            })
            let runningCovered = paired.flatMap(\.rows).contains(where: \.isSelected)
            let news = newSection(in: mine)
            sections += news
            sections += paired
            let yours = yoursSection(in: mine, covered: covered, runningCovered: runningCovered)
            sections += yours
            let listed = covered.union(yours.flatMap(\.rows).compactMap { $0.candidate?.id })
                .union(sections.first { $0.id == "·new" }?.rows.compactMap { $0.candidate?.id } ?? [])
            let look = intelReading.look(on: machine, among: Set(mine.map(\.id)), covered: listed)
            intelReading.looks = look.map { [machine: $0] } ?? [:]
            let suggested = lookSection(look, in: mine)
            suggestion = suggested.first?.rows.first
            if !lookInRail { sections.insert(contentsOf: suggested, at: news.count) }
            sections += freeSection(in: whole)
        } else {
            intelReading.looks = [:]
            suggestion = nil
        }
        let local = localSection(from: matches)
        hiding += local.filter(\.isCollapsed).reduce(0) { $0 + $1.count }
        sections += local
        let earlier = query.isEmpty ? retired : []
        var byFamily: [ModelFamily: [(ModelCandidate, [Int])]] = [:]
        for (candidate, highlight) in matches
        where !candidate.isLocal && !earlier.contains(candidate.id) {
            byFamily[candidate.family, default: []].append((candidate, highlight))
        }
        for family in byFamily.keys.sorted() {
            let entries = byFamily[family] ?? []
            var detail = Self.modelCount(entries.count)
            let providers = Set(entries.flatMap { $0.0.offers.map(\.providerID) })
            if providers.count > 1 { detail += " · " + Self.providerCount(providers.count) }
            let oneHouse = Set(entries.map { $0.0.primary.providerID }).count < 2
            let shut = query.isEmpty && collapsed.contains(family.key)
            if shut { hiding += entries.count }
            sections.append(
                ModelChooserSection(
                    id: family.key, title: heading(of: family), detail: detail,
                    rows: shut
                        ? []
                        : entries.flatMap {
                            rows(
                                for: $0.0, section: family.key, highlight: $0.1,
                                namesProvider: !oneHouse)
                        },
                    canCollapse: query.isEmpty, isCollapsed: shut, count: entries.count))
        }
        sections += earlierSection(from: matches.filter { earlier.contains($0.0.id) })
        if query.isEmpty { sections += awaySections(in: whole) }
        let elsewhere = elsewhereSection()
        elsewhereMatched = elsewhere.reduce(0) { $0 + $1.count }
        sections += elsewhere
        sections += literalSections()
        let keys = pinnedKeys
        let fresh = Set(arrivals.flatMap { profileID, raws in raws.map { profileID + "·" + $0 } })
        markShown(sections, fresh: fresh)
        var marked: Set<String> = []
        self.sections = sections.map { section in
            ModelChooserSection(
                id: section.id, title: section.title, detail: section.detail,
                rows: section.rows.map { row in
                    var row = decorated(row, pinned: keys, memo: &memo)
                    row.isNew = row.selection.map { fresh.contains(row.profileID + "·" + $0.rawValue) } ?? false
                    row.pulse = pulse(of: row, marked: &marked)
                    return row
                },
                canCollapse: section.canCollapse,
                isCollapsed: section.isCollapsed, count: section.count)
        }
        suggestion = suggestion.map { decorated($0, pinned: keys, memo: &memo) }
        rowMemo = memo
        self.hidden = hiding
        rows = self.sections.flatMap(\.rows)
    }

    /// Moves the suggestion out of the list into a column of its own, or back to the list's head.
    public mutating func setLookInRail(_ rail: Bool) {
        guard rail != lookInRail else { return }
        let anchor = focused?.anchor
        lookInRail = rail
        rebuild()
        cursor = rows.firstIndex { $0.anchor == anchor && $0.sectionID != Self.lookID }
            ?? rows.firstIndex { $0.isSelected } ?? 0
    }

    /// Tells the chooser the level it is aiming with, so every row reads the level a pick would
    /// run at; nil takes the readings away.
    public mutating func setAim(_ aim: ChooserAim?) {
        guard aim != self.aim else { return }
        self.aim = aim
        rebuild()
    }

    /// Whether any row showing can be opened onto its other doors, for a hint that names the
    /// chevron only when there is one.
    public var canExpandAny: Bool { rows.contains(where: \.canExpand) }

    /// Opens or shuts one heading. Answers whether anything happened, so a key that finds nothing
    /// to fold can go on meaning what it usually means.
    @discardableResult
    public mutating func setCollapsed(_ shut: Bool, section id: String) -> Bool {
        guard query.isEmpty, sections.first(where: { $0.id == id })?.canCollapse == true else {
            return false
        }
        if id == Self.lookID {
            guard shut else { return false }
            let anchor = focused?.anchor
            skipLook()
            cursor = rows.firstIndex { $0.anchor == anchor && $0.sectionID != Self.lookID }
                ?? min(cursor, max(0, rows.count - 1))
            return true
        }
        guard collapsed.contains(id) != shut else { return false }
        let anchor = focused?.anchor
        if shut { collapsed.insert(id) } else { collapsed.remove(id) }
        rebuild()
        cursor =
            rows.firstIndex { $0.sectionID == id && (!shut || $0.anchor == anchor) }
            ?? rows.firstIndex { $0.anchor == anchor }
            ?? min(cursor, max(0, rows.count - 1))
        return true
    }

    @discardableResult
    public mutating func toggleSection(_ id: String) -> Bool {
        setCollapsed(!collapsed.contains(id), section: id)
    }

    /// Every heading at once — the two presses a long list is worth having. Opening leaves the
    /// earlier versions shut: they were put away because nobody came for them, and the press
    /// that opens a catalog should not bring them back. The free models stay at their best few,
    /// since every one of them is in the list that press opens.
    @discardableResult
    public mutating func setAllCollapsed(_ shut: Bool) -> Bool {
        guard query.isEmpty else { return false }
        let foldable = Set(sections.filter(\.canCollapse).map(\.id)).subtracting([Self.lookID])
        let kept = foldable.filter { [Self.earlierID, Self.freeID].contains($0) || $0.hasPrefix(Self.awayPrefix) }
        let next = shut ? collapsed.union(foldable) : collapsed.subtracting(foldable.subtracting(kept))
        guard next != collapsed else { return false }
        let anchor = focused?.anchor
        collapsed = next
        rebuild()
        cursor = rows.firstIndex { $0.anchor == anchor } ?? 0
        return true
    }

    /// Whether anything is folded right now, so a client can name the press it is offering.
    public var hasCollapsedSections: Bool {
        sections.contains { $0.isCollapsed }
    }

    /// What the one press at the top of the list would do, and to how much. `nil` when there is
    /// nothing to fold either way — a control that cannot change anything is not offered.
    public var foldAction: (title: String, collapses: Bool)? {
        let folding = sections.filter {
            $0.canCollapse && ![Self.lookID, Self.freeID].contains($0.id) && !$0.id.hasPrefix(Self.awayPrefix)
        }
        guard !folding.isEmpty else { return nil }
        if hidden > 0 {
            return (Localized.text("Show %@ more", "\(hidden)"), false)
        }
        guard folding.count > 1 else { return nil }
        return (Localized.text("Fold all"), true)
    }
}
