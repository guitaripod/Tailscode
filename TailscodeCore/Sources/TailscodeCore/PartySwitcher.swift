import CodingAgentKit
import Foundation

/// One model as the party's search lists it: the model once, however many servers and doors run
/// it, on the way a pick of it would take, with the other ways one key away.
public struct SwitcherRow: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    /// The letters of the title the query matched, for a client that marks them.
    public let highlight: [Int]
    public let chip: ModelChip?
    /// Every way this model can be run, each with how much the person has used it.
    public let routes: [ModelRoute]
    let picks: [ModelPick]
    /// The route a pick takes, as an index into `routes`.
    public let chosen: Int
    /// The party slot that already holds it, when one does.
    public let slot: Int?
    /// The level a pick would run at, in a word; nil where the model takes none.
    public let level: String?
    public let bars: Int
    /// The pair a pick files in the party: the route's model at the level it would run at.
    public let preset: ModelPreset
    /// Whether this is what the chat in hand runs right now.
    public let isRunning: Bool

    public var route: ModelRoute { routes[chosen] }
    public var pick: ModelPick { picks[chosen] }
    public var place: String { route.place }
    /// Whether a pick changes the chat in hand in place rather than moving the work.
    public var stays: Bool { !pick.isElsewhere }
    /// "3 routes" where there is more than one way to run it, so the key that turns them is offered
    /// only where it would do something.
    public var others: String? {
        routes.count > 1 ? Localized.text("%d routes", routes.count) : nil
    }

    public var spoken: String {
        var parts = [title, Localized.text("on %@", route.server)]
        if let door = route.door { parts.append(Localized.text("via %@", door)) }
        if let level { parts.append(level) }
        if let slot { parts.append(Localized.text("Slot %d", slot + 1)) }
        if let others { parts.append(others) }
        return parts.joined(separator: ", ")
    }
}

public struct SwitcherSection: Sendable, Hashable, Identifiable {
    public let id: String
    /// Empty where the list is one section and a heading would only be chrome.
    public let title: String
    public let rows: [SwitcherRow]
}

/// The search inside the party: one field over every model on every server a person has.
///
/// The party answers "one of my six"; the full chooser answers "what does this machine run". This
/// is the reach between them: type three letters, get the model once, on the route this person
/// actually uses, and take it with Enter. A model several servers run is one row, not five; which
/// of them a pick goes to is `ModelRoutes`' answer, written on the row, and turned with one key.
///
/// It serves two purposes with one list: taking a model for the chat, and filling a slot.
public struct PartySwitcher: Sendable, Equatable {
    public enum Purpose: Sendable, Equatable {
        case take
        case fill(Int)
    }

    /// How many models the list opens on before anything is typed.
    public static let openingLimit = 12
    /// How many it lists for a query: past this a person types another letter rather than reads on.
    public static let limit = 40

    public private(set) var purpose: Purpose
    public private(set) var query = ""
    public private(set) var cursor = 0
    public private(set) var sections: [SwitcherSection] = []
    public private(set) var rows: [SwitcherRow] = []

    private let chooser: ModelChooser
    private let slots: [PartySlot?]
    private let running: ModelSelection?
    private let effort: String?
    private let agentOptions: [String]
    private let uses: [String: [String: ModelRouteUse]]
    /// Whether there is a conversation to bring along when a pick lands on another server.
    private let carriesChat: Bool
    private var turned: [String: String] = [:]

    public init(
        sources: [ModelSource], running: ModelSelection?, effort: String?, agentOptions: [String],
        purpose: Purpose = .take, slots: [PartySlot?] = ModelParty.slots(),
        recents: [ModelSelection] = RecentModelsStore.all(), quotas: [UsageQuota] = [],
        uses: [String: [String: ModelRouteUse]] = ModelRouteLedger.all(), carriesChat: Bool = true,
        reached: Set<ModelSelection> = ModelReach.lately()
    ) {
        self.chooser = ModelChooser(
            sources: sources, selected: running, recents: recents, favorites: [], quotas: quotas,
            pins: [], reached: reached)
        self.slots = slots
        self.running = running
        self.effort = effort
        self.agentOptions = agentOptions
        self.uses = uses
        self.purpose = purpose
        self.carriesChat = carriesChat
        rebuild()
    }

    public var isSearching: Bool { !query.isEmpty }
    public var focused: SwitcherRow? { rows.indices.contains(cursor) ? rows[cursor] : nil }

    public mutating func search(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed != query else { return }
        query = trimmed
        cursor = 0
        rebuild()
    }

    public mutating func aim(at purpose: Purpose) {
        guard purpose != self.purpose else { return }
        self.purpose = purpose
        rebuild()
    }

    public mutating func move(by delta: Int) {
        guard !rows.isEmpty else { return }
        cursor = max(0, min(rows.count - 1, cursor + delta))
    }

    public mutating func focus(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        cursor = index
    }

    /// Turns the focused row to its next way of running, round and round, and keeps it there for
    /// as long as the list is open.
    @discardableResult
    public mutating func turn(by delta: Int = 1) -> Bool {
        guard let row = focused, row.routes.count > 1 else { return false }
        let count = row.routes.count
        let next = ((row.chosen + delta) % count + count) % count
        turned[row.id] = row.routes[next].id
        rebuild()
        return true
    }

    /// Points one row at one of its routes, for a client that lists them.
    public mutating func turn(_ rowID: String, to routeID: String) {
        turned[rowID] = routeID
        rebuild()
    }

    /// What Enter does to the row in focus, said before it is pressed.
    public var consequence: String? {
        guard let row = focused else { return nil }
        if case .fill(let slot) = purpose {
            return Localized.text("Files it in slot %d, on %@", slot + 1, row.route.server)
        }
        if row.isRunning { return Localized.text("This chat already runs it") }
        if row.stays { return Localized.text("Switches this chat") }
        return carriesChat
            ? Localized.text(
                "Continues on %@, and your chat comes along as a brief", row.pick.serverName)
            : Localized.text("Asks %@", row.pick.serverName)
    }

    /// The line for a query nothing answers.
    public var emptyLine: String? {
        guard rows.isEmpty else { return nil }
        return query.isEmpty
            ? Localized.text("Type to search every model on every server")
            : Localized.text("No model on any server matches “%@”", query)
    }

    private mutating func rebuild() {
        var sections: [SwitcherSection] = []
        if query.isEmpty {
            let start = opening()
            let used = start.used.compactMap { row(for: $0.entries, highlight: $0.highlight) }
            let more = start.more.compactMap { row(for: $0.entries, highlight: $0.highlight) }
            let party = purpose == .take ? used.filter { $0.slot != nil } : []
            let mine = purpose == .take ? used.filter { $0.slot == nil } : used
            if !party.isEmpty {
                sections.append(
                    SwitcherSection(id: "party", title: Localized.text("In your party"), rows: party))
            }
            if !mine.isEmpty {
                sections.append(
                    SwitcherSection(
                        id: "models", title: Localized.text("Your most used"), rows: mine))
            }
            if !more.isEmpty, let server = home {
                let title =
                    used.isEmpty
                    ? Localized.text("On %@", server.title)
                    : Localized.text("More on %@", server.title)
                sections.append(SwitcherSection(id: "more", title: title, rows: more))
            }
        } else {
            let built = answering().compactMap { row(for: $0.entries, highlight: $0.highlight) }
            let party = purpose == .take ? built.filter { $0.slot != nil } : []
            let rest = purpose == .take ? built.filter { $0.slot == nil } : built
            if !party.isEmpty {
                sections.append(
                    SwitcherSection(id: "party", title: Localized.text("In your party"), rows: party))
            }
            if !rest.isEmpty {
                sections.append(
                    SwitcherSection(
                        id: "models",
                        title: party.isEmpty ? "" : Localized.text("Everything else"), rows: rest))
            }
        }
        self.sections = sections
        rows = sections.flatMap(\.rows)
        cursor = rows.isEmpty ? 0 : min(cursor, rows.count - 1)
    }

    /// The server the list was opened from, or the first one where none is in hand.
    private var home: ModelSource? {
        chooser.sources.first(where: \.isCurrent) ?? chooser.sources.first
    }

    private struct Found {
        var entries: [ModelCandidate]
        var highlight: [Int]
    }

    /// The same model on five servers is five candidates and one answer.
    private static func key(_ candidate: ModelCandidate) -> String {
        candidate.profileID.isEmpty
            ? candidate.id : String(candidate.id.dropFirst(candidate.profileID.count + 1))
    }

    private func grouped(_ matches: [(ModelCandidate, [Int])]) -> [Found] {
        var order: [String] = []
        var groups: [String: Found] = [:]
        for (candidate, highlight) in matches {
            let key = Self.key(candidate)
            if groups[key] == nil {
                order.append(key)
                groups[key] = Found(entries: [], highlight: highlight)
            }
            groups[key]?.entries.append(candidate)
        }
        return order.compactMap { groups[$0] }
    }

    private func answering() -> [Found] {
        Array(grouped(chooser.matches(in: chooser.candidates, asking: query)).prefix(Self.limit))
    }

    /// Before a letter is typed: the models this person runs, most used first, and after them
    /// what the server in hand offers, so a device nobody has picked on yet still opens on a
    /// list rather than on an instruction to type.
    private func opening() -> (used: [Found], more: [Found]) {
        let all = grouped(chooser.offered(chooser.candidates).map { ($0, []) })
        func chats(_ found: Found) -> Int {
            found.entries.reduce(0) { sum, candidate in
                sum
                    + candidate.offers.reduce(0) {
                        $0 + (uses[$1.selection.rawValue]?[candidate.profileID]?.chats ?? 0)
                    }
            }
        }
        let used = all.map { ($0, chats($0)) }.filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }.prefix(Self.openingLimit).map(\.0)
        let room = Self.openingLimit - used.count
        guard room > 0, let home else { return (Array(used), []) }
        let taken = Set(used.compactMap { $0.entries.first.map(Self.key) })
        let more = all.filter { found in
            guard let first = found.entries.first, !taken.contains(Self.key(first)) else {
                return false
            }
            return found.entries.contains { $0.profileID == home.profileID }
        }
        return (Array(used), Array(more.prefix(room)))
    }

    private func row(for entries: [ModelCandidate], highlight: [Int]) -> SwitcherRow? {
        var routes: [ModelRoute] = []
        var picks: [ModelPick] = []
        var seen: Set<String> = []
        for candidate in entries {
            guard let source = chooser.sources.first(where: { $0.profileID == candidate.profileID })
            else { continue }
            for offer in candidate.offers {
                let route = ModelRoutes.route(
                    offer.selection, on: source,
                    use: uses[offer.selection.rawValue]?[source.profileID] ?? ModelRouteUse())
                guard seen.insert(route.id).inserted else { continue }
                routes.append(route)
                picks.append(
                    ModelPick(
                        profileID: source.profileID, selection: offer.selection,
                        isElsewhere: candidate.isElsewhere, serverName: candidate.serverName,
                        modelName: candidate.name))
            }
        }
        guard let first = entries.first, !routes.isEmpty else { return nil }
        let id = Self.key(first)
        let held = slots.firstIndex { slot in
            guard let slot else { return false }
            return routes.contains { $0.selection == slot.preset.selection }
        }
        let chosen = chosenRoute(id: id, routes: routes, slot: held.flatMap { slots[$0] })
        let route = routes[chosen]
        let source = chooser.sources.first { $0.profileID == route.profileID }
        let models = source?.models ?? []
        let options = ModelEffort.ladder(
            models: models, selection: route.selection, agent: source?.backend,
            agentOptions: agentOptions)
        let takes = ModelEffort.isOffered(options: options)
        let asked: String?
        let pair: PresetEffort
        if let slot = held.flatMap({ slots[$0] }), slot.preset.selection == route.selection {
            asked = slot.preset.asks(current: effort)
            pair = slot.preset.effort
        } else {
            asked = ModelEffort.carry(effort, options: options).level
            pair = takes ? asked.map(PresetEffort.level) ?? .server : .keep
        }
        let face = ModelDial.face(modelWord: "", effort: asked, options: options)
        let isRunning = route.isCurrent && !picks[chosen].isElsewhere && route.selection == running
        return SwitcherRow(
            id: id, title: ModelBadge.fullName(for: route.selection, in: models),
            highlight: highlight,
            chip: ModelBadge.chip(selection: route.selection, effort: nil, catalog: models),
            routes: routes, picks: picks, chosen: chosen, slot: held,
            level: takes
                ? (face.isServer ? Localized.text("server decides") : face.effortWord) : nil,
            bars: takes ? face.heat : 0,
            preset: ModelPreset(selection: route.selection, effort: pair), isRunning: isRunning)
    }

    /// Which way a row points: the one the person turned it to; else, for a model in the party,
    /// its slot's own route; else the one they use most, on the chat's own server when that is the
    /// same agent with the same door; and for a model never used, the chat's own server first.
    private func chosenRoute(id: String, routes: [ModelRoute], slot: PartySlot?) -> Int {
        func index(of route: ModelRoute?) -> Int? {
            route.flatMap { wanted in routes.firstIndex { $0.id == wanted.id } }
        }
        if let turned = turned[id], let kept = routes.firstIndex(where: { $0.id == turned }) {
            return kept
        }
        if let slot {
            let same = routes.filter { $0.selection == slot.preset.selection }
            if let held = index(of: ModelRoutes.choose(same, home: slot.home)) { return held }
        }
        let used = routes.filter { $0.use.chats > 0 || $0.use.last > 0 }
        if let most = used.max(by: { $1.use.outranks($0.use) }) {
            let same = routes.filter { $0.selection == most.selection }
            if let taken = index(of: ModelRoutes.choose(same, home: most.profileID)) { return taken }
        }
        return routes.firstIndex(where: \.isCurrent) ?? 0
    }
}
