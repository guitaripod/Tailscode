import CodingAgentKit
import Foundation

/// Everything about the model in focus, for the pane beside the full list.
///
/// A list answers "which"; this answers "what is it, where does it run, and what happens if I
/// take it" without leaving the list: the model's own facts, every server and door that runs it
/// with how much this person has used each, the level a pick would run at, and the party slot
/// that holds it. It is read for the row under the cursor, so walking the list with the arrows
/// is reading the catalog.
public struct ModelInspector: Sendable, Equatable {
    public struct Fact: Sendable, Hashable {
        public let value: String
        public let label: String
    }

    public let title: String
    /// The id a request carries, door and all, for a person who needs to paste it somewhere.
    public let id: String
    public let chip: ModelChip?
    /// What kind of door the row goes through and what the model can read, as short words.
    public let tags: [String]
    public let facts: [Fact]
    /// The levels the model takes, coldest first, the server's own choice last.
    public let rungs: [EffortRung]
    /// The rung a pick would run at, by its id.
    public let rung: String?
    /// Every way to run this model on every server, the row's own among them.
    public let routes: [ModelRoute]
    /// The row's own route, by its id.
    public let route: String?
    /// What taking the row does to the conversation in hand.
    public let consequence: String
    /// What would stop a send: a used-up window on the account that bills it.
    public let wall: String?
    /// What a switch costs a long conversation, when it is worth saying.
    public let switchCost: String?
    /// The party slot that holds this model, when one does.
    public let slot: Int?
    public let isRunning: Bool
    /// What OpenRouter's catalog and week say about it, against a model the person uses.
    public var intel: ModelIntelCard? = nil

    public var takesLevels: Bool { !rungs.isEmpty }

    /// The level one step warmer or cooler than the one a pick would run at, for a key that
    /// climbs the ladder. The server's own choice sits under the coldest level, so stepping down
    /// from the bottom hands the choice back and stepping up from it takes the coldest. Nil where
    /// there is no further rung that way.
    public func level(stepping delta: Int) -> EffortRung? {
        let ordered = rungs.filter(\.isServer) + rungs.filter { !$0.isServer }
        guard let at = ordered.firstIndex(where: { $0.id == rung }) else { return ordered.first }
        let next = at + delta
        return ordered.indices.contains(next) && next != at ? ordered[next] : nil
    }
}

extension ModelChooser {
    /// The inspector for a row, or for the row in focus. Empty for the server's own default and
    /// for an id typed by hand, which have no catalog entry to read.
    public func inspector(
        for row: ModelChooserRow? = nil, effort: String? = nil, agentOptions: [String] = [],
        contextTokens: Int? = nil, quotas: [UsageQuota] = [], context: ChooserContext = .chat,
        slots: [PartySlot?] = ModelParty.slots(),
        uses: [String: [String: ModelRouteUse]] = ModelRouteLedger.all(),
        speed: (String) -> ModelSpeedLedger.Reading? = { ModelSpeedLedger.shared.reading(model: $0) }
    ) -> ModelInspector? {
        guard let row = row ?? focused else { return nil }
        let candidate: ModelCandidate
        let offer: ModelOffer
        switch row.kind {
        case .candidate(let value):
            candidate = value
            offer = value.primary
        case .alternate(let value, let door):
            candidate = value
            offer = door
        case .auto, .literal:
            return nil
        }
        guard let source = sources.first(where: { $0.profileID == candidate.profileID }) else {
            return nil
        }
        let selection = offer.selection
        let options = ModelEffort.options(
            models: source.models, selection: selection, agentOptions: agentOptions)
        let takes = ModelEffort.isOffered(options: options)
        let ladder = ModelDial.rungs(options: options)
        let rungs: [EffortRung] =
            takes ? Array(ladder.dropLast().reversed()) + [ladder.last].compactMap { $0 } : []
        let asked = row.reading?.level ?? ModelEffort.carry(effort, options: options).level
        let rung = rungs.first { rung in
            switch (rung.level, asked) {
            case (nil, nil): return true
            case (let one?, let other?): return EffortVocabulary.same(one, other)
            default: return false
            }
        }
        let routes = offered(
            routes(of: candidate, uses: uses, keeping: selection), keeping: selection)
        let own = routes.first { $0.profileID == source.profileID && $0.selection == selection }
        let isRunning = !candidate.isElsewhere && selection == selected
        var facts: [ModelInspector.Fact] = []
        if let window = offer.model.contextWindow, window > 0 {
            facts.append(.init(value: StatusFacts.tokens(window), label: Localized.text("context")))
        }
        let levels = ModelDial.ascending(options: options)
        facts.append(
            .init(
                value: levels.isEmpty ? Localized.text("none") : "\(levels.count)",
                label: Localized.text("levels")))
        if let measured = speed(selection.modelID) {
            facts.append(
                .init(
                    value: "\(Int(measured.tokensPerSecond.rounded()))",
                    label: Localized.text("tok/s here")))
        }
        let chats = routes.reduce(0) { $0 + $1.use.chats }
        facts.append(.init(value: "\(chats)", label: Localized.text("your chats")))
        var tags = [own?.kind.title ?? ModelDoorKind.of(selection, in: source.models).title]
        tags += ModelFact.of(candidate).filter(\.isCapability).map(\.label)
        let moves = context == .chat && !isRunning && !candidate.isElsewhere
        var inspector = ModelInspector(
            title: ModelBadge.fullName(for: selection, in: source.models), id: selection.rawValue,
            chip: ModelBadge.chip(selection: selection, effort: nil, catalog: source.models),
            tags: tags, facts: facts, rungs: rungs, rung: rung?.id, routes: routes,
            route: own?.id,
            consequence: Self.consequence(
                of: candidate, on: source, isRunning: isRunning, context: context),
            wall: ModelChooser.wall(for: offer, named: candidate.name, quotas: quotas)
                .map(QuotaSurface.bannerBody),
            switchCost: moves ? SwitchCost.line(contextTokens: contextTokens) : nil,
            slot: slots.firstIndex { $0?.preset.selection == selection }, isRunning: isRunning)
        inspector.intel = intelReading.facts(of: candidate).map { intelCard(for: candidate, intel: $0) }
        return inspector
    }

    /// What taking a row does, said for where the list was opened from: a chat in hand is switched
    /// or carried, a message not yet sent is only aimed, a question asked again branches, and a
    /// slot being filled takes the model and remembers the server it was picked on.
    static func consequence(
        of candidate: ModelCandidate, on source: ModelSource, isRunning: Bool,
        context: ChooserContext
    ) -> String {
        switch context {
        case .chat:
            if isRunning { return Localized.text("This chat already runs it") }
            return candidate.isElsewhere
                ? Localized.text(
                    "Continues on %@, and your chat comes along as a brief", source.title)
                : Localized.text("Switches this chat")
        case .composer:
            return candidate.isElsewhere
                ? Localized.text("Aims your message at %@", source.title)
                : Localized.text("Your message goes to it")
        case .serverDefault:
            return Localized.text("New chats on %@ start with it", source.title)
        case .branch:
            return Localized.text("Asks the question again in a new chat on %@", source.title)
        case .party:
            return Localized.text("Goes into the slot, filed on %@", source.title)
        }
    }

    /// Every server and door that runs the model a candidate stands for, each said once. A door
    /// that lists the model twice, as its alias and as a dated or a preview release, is one way
    /// to run it and not two lines that read alike: the release `selection` names stands for the
    /// door, else the one used most, else the first, which is the one a row picks.
    func routes(
        of candidate: ModelCandidate, uses: [String: [String: ModelRouteUse]],
        keeping selection: ModelSelection? = nil
    ) -> [ModelRoute] {
        var order: [String] = []
        var kept: [String: ModelRoute] = [:]
        for route in everyRoute(of: candidate, uses: uses) {
            let key = [route.profileID, route.selection.providerID, route.gate ?? ""].joined(separator: "·")
            guard let held = kept[key] else {
                order.append(key)
                kept[key] = route
                continue
            }
            if held.selection == selection { continue }
            if route.selection == selection || route.use.outranks(held.use) { kept[key] = route }
        }
        return order.compactMap { kept[$0] }
    }

    /// One route for every offer of the model on every server, as the catalogs list them.
    private func everyRoute(
        of candidate: ModelCandidate, uses: [String: [String: ModelRouteUse]]
    ) -> [ModelRoute] {
        let key = Self.fleetKey(candidate)
        var found: [ModelRoute] = []
        for other in candidates where Self.fleetKey(other) == key {
            guard let source = sources.first(where: { $0.profileID == other.profileID }) else {
                continue
            }
            for offer in other.offers {
                found.append(
                    ModelRoutes.route(
                        offer.selection, on: source,
                        use: uses[offer.selection.rawValue]?[source.profileID] ?? ModelRouteUse()))
            }
        }
        return found
    }

    /// A candidate's identity with its server taken off: the same on every machine that runs it.
    static func fleetKey(_ candidate: ModelCandidate) -> String {
        candidate.profileID.isEmpty
            ? candidate.id : String(candidate.id.dropFirst(candidate.profileID.count + 1))
    }

    /// Moves the list to the machine and door a route names and puts the cursor on its model, so
    /// choosing a route in the inspector is choosing a row.
    @discardableResult
    public mutating func reveal(_ route: ModelRoute) -> Bool {
        guard machines.contains(where: { $0.profileID == route.profileID }) else { return false }
        if !query.isEmpty { search("") }
        setMachine(route.profileID)
        if door != nil { setDoor(nil) }
        guard
            let candidate = candidates.first(where: {
                $0.profileID == route.profileID && $0.carries(route.selection)
            })
        else { return false }
        if revealFree(route) { return true }
        setCollapsed(false, section: home(of: candidate))
        if candidate.primary.selection != route.selection,
            let at = rows.firstIndex(where: { row in
                if case .candidate(let shown) = row.kind { return shown.id == candidate.id && row.sectionID != Self.freeID }
                return false
            })
        {
            setExpanded(true, at: at)
        }
        guard
            let at = rows.firstIndex(where: {
                $0.profileID == route.profileID && $0.selection == route.selection
                    && $0.sectionID != ModelChooser.yoursID
            }) ?? rows.firstIndex(where: {
                $0.profileID == route.profileID && $0.selection == route.selection
            })
        else { return false }
        focus(at)
        return true
    }
}
