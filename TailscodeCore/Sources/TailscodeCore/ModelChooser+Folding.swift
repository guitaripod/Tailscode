import CodingAgentKit
import Foundation

extension ModelChooser {
    /// Folds a flat catalog into candidates. Identity is the model's own name where it has one and
    /// its id otherwise, normalised so "Claude Sonnet 4.5" and "claude-sonnet-4-5" are one model
    /// reached two ways; a local model never folds into a hosted one.
    public static func fold(_ models: [ModelInfo], preferred: ModelSelection? = nil) -> [ModelCandidate] {
        fold(
            source: ModelSource(
                profileID: "", name: "", backend: .claudeCode, models: models, isCurrent: true,
                allowsServerDefault: true, acceptsAnyModelID: false),
            preferred: preferred)
    }

    /// Folds one server's catalog. Identity carries the server, because the same model on two
    /// machines is two answers to "where does this run" and only one of them keeps the chat where
    /// it is.
    ///
    /// Which door a collapsed row picks is decided here: the door the chat is already on wins —
    /// a re-pick must not silently move the billing — then a door the person picked this model
    /// through before (`remembered`, the latest first), then the model's own house over a
    /// reseller fronting it, because someone who configured a key for a model and picks that
    /// model wants their key, not the plan's. Everything else keeps catalog order.
    static func fold(
        source: ModelSource, preferred: ModelSelection? = nil, remembered: [ModelSelection] = []
    ) -> [ModelCandidate] {
        let reach = reach(of: remembered)
        return CatalogShelves.shared.shelf(for: source.models).places.map {
            candidate($0, on: source, preferred: preferred, reach: reach)
        }
    }

    /// The one folded row that carries a selection on a server, without folding the rest.
    static func candidate(
        carrying selection: ModelSelection, on source: ModelSource, preferred: ModelSelection? = nil
    ) -> ModelCandidate? {
        let shelf = CatalogShelves.shared.shelf(for: source.models)
        guard let index = shelf.doors[selection] else { return nil }
        return candidate(shelf.places[index], on: source, preferred: preferred, reach: [:])
    }

    private static func reach(of remembered: [ModelSelection]) -> [ModelSelection: Int] {
        Dictionary(remembered.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
    }

    /// A place on a catalog's shelf as a row for this chat: the door it means first, and the
    /// server it is on.
    private static func candidate(
        _ place: CatalogShelf.Place, on source: ModelSource, preferred: ModelSelection?,
        reach: [ModelSelection: Int]
    ) -> ModelCandidate {
        var offers = place.led
        if offers.count > 1,
            offers.contains(where: { $0.selection == preferred || reach[$0.selection] != nil })
        {
            offers = place.offers.sorted { leads($0, $1, preferred: preferred, reach: reach) }
        }
        let admitted = source.engine.admits(place.first)
        return ModelCandidate(
            id: source.profileID.isEmpty ? place.key : "\(source.profileID)·\(place.key)",
            name: place.name,
            family: place.standing.family(
                leads: admitted && source.engine != .open && source.isCurrent),
            offers: offers,
            profileID: source.profileID,
            serverName: source.isCurrent && !admitted
                ? Self.engineWords(place.first, on: source) : source.name,
            isElsewhere: !source.isCurrent || !admitted)
    }

    /// Reads a catalog once: everything about its folding that only the catalog decides.
    static func shelve(_ models: [ModelInfo]) -> CatalogShelf {
        var order: [String] = []
        var groups: [String: [ModelInfo]] = [:]
        for (model, key) in zip(models, keys(of: models)) {
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(model)
        }
        let agents = AgentShelf(order.compactMap { groups[$0]?.first })
        return CatalogShelf(
            places: order.compactMap { key in
                guard let entries = groups[key], let first = entries.first else { return nil }
                let offers = entries.map(ModelOffer.init(model:))
                let name = displayName(of: entries)
                return CatalogShelf.Place(
                    key: key, first: first, name: name.isEmpty ? first.id : name, offers: offers,
                    led: offers.sorted { leads($0, $1, preferred: nil, reach: [:]) },
                    standing: standing(of: first, named: name, among: agents))
            })
    }

    /// Whether `lhs` is the door a folded row should pick ahead of `rhs`.
    private static func leads(
        _ lhs: ModelOffer, _ rhs: ModelOffer, preferred: ModelSelection?,
        reach: [ModelSelection: Int]
    ) -> Bool {
        if lhs.isLocal != rhs.isLocal { return lhs.isLocal }
        if let preferred {
            let lh = lhs.selection == preferred, rh = rhs.selection == preferred
            if lh != rh { return lh }
        }
        let (reachedL, reachedR) = (reach[lhs.selection] ?? Int.max, reach[rhs.selection] ?? Int.max)
        if reachedL != reachedR { return reachedL < reachedR }
        if let left = lhs.gate, let right = rhs.gate {
            if left.standing != right.standing { return left.standing < right.standing }
            if left != right {
                return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
            }
            let (datedL, datedR) = (isDated(lhs.model), isDated(rhs.model))
            if datedL != datedR { return !datedL }
            let (variantL, variantR) = (isVariant(lhs.model), isVariant(rhs.model))
            if variantL != variantR { return !variantL }
        }
        let lhDirect = ProviderIdentity.slug(lhs.providerID) != "opencode"
        let rhDirect = ProviderIdentity.slug(rhs.providerID) != "opencode"
        if lhDirect != rhDirect { return lhDirect }
        if described(lhs) != described(rhs) { return described(lhs) }
        return lhs.doorName.localizedCaseInsensitiveCompare(rhs.doorName) == .orderedAscending
    }

    /// What a server's agents amount to beside each other: which of them list enough hosted
    /// models to be divided by house, and the order they stand in, the longest catalog first.
    private struct AgentShelf {
        let divided: Set<String>
        let standing: [String: Int]

        init(_ models: [ModelInfo]) {
            var hosted: [String: Int] = [:]
            var all: [String: Int] = [:]
            for model in models where model.agentName != nil {
                all[model.providerID, default: 0] += 1
                if !ModelOffer(model: model).isLocal { hosted[model.providerID, default: 0] += 1 }
            }
            divided = Set(hosted.filter { $0.value > ModelFamily.divideFrom }.keys)
            let ordered = all.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            standing = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($0.element.key, $0.offset) })
        }
    }

    /// The heading a model is listed under: its house, and for a model an agent hosts the agent,
    /// or the agent and the house where the agent lists more than one heading can hold.
    private static func standing(
        of model: ModelInfo, named name: String, among agents: AgentShelf
    ) -> CatalogShelf.Standing {
        guard let agent = model.agentName else {
            return .house(ModelFamily.of(name: name, id: model.id, providerID: model.providerID))
        }
        let divided = agents.divided.contains(model.providerID)
        return .agent(
            id: model.providerID, name: agent,
            house: divided ? ModelFamily.of(name: name, id: model.id) : nil,
            standing: agents.standing[model.providerID] ?? 0)
    }

    /// The name a folded row wears. Several doors spell one model several ways — the id, the id
    /// with a date on it, the name its maker gave it — and the row takes the one a person would
    /// say: a name that is not a dated snapshot's, a spelled name over a bare id, then the longest.
    private static func displayName(of entries: [ModelInfo]) -> String {
        guard entries.first?.agentName != nil else {
            return entries.map(\.name).max { $0.count < $1.count } ?? ""
        }
        let names = entries.map(ModelGate.bareName)
        func score(_ name: String) -> (Int, Int, Int, Int) {
            let dated = spokenTokens(name).count < ModelNeedles.tokens(name).count
            let served = spokenTokens(name).count - modelTokens(name).count
            let spelled = name.contains(" ") || name.contains(where: \.isUppercase)
            return (dated ? 0 : 1, -served, spelled ? 1 : 0, name.count)
        }
        return withoutSnapshotStamp(names.max { score($0) < score($1) } ?? "")
    }

    /// A provider can print the snapshot a release now points at at the end of its name
    /// (`DeepSeek V4.1 Flash 1017`). The row names the model, and only a door's own id keeps the
    /// stamp, so the name reads the same whichever doors a server has keys for.
    private static func withoutSnapshotStamp(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let space = trimmed.lastIndex(of: " ") else { return trimmed }
        let stamp = trimmed[trimmed.index(after: space)...]
        guard stamp.count >= 4, stamp.allSatisfy(\.isNumber) else { return trimmed }
        let bare = trimmed[..<space].trimmingCharacters(in: .whitespacesAndNewlines)
        return bare.isEmpty ? trimmed : bare
    }

    /// Where a model runs when it is on the chat's own machine but with another agent: the
    /// machine and the agent, so "Continue on arch with Hermes?" says what moves.
    static func engineWords(_ model: ModelInfo, on source: ModelSource) -> String {
        let agent = model.agentName.map { ServerLabel.hosted(id: model.providerID, name: $0) }
        return Localized.text("%@ with %@", source.name, agent ?? ServerLabel.agent(source.backend))
    }

    /// The same words for a pair known by its name alone: the agent the catalog lists it under,
    /// and the server's own agent for one it does not list.
    static func engineWords(_ selection: ModelSelection, on source: ModelSource) -> String {
        guard let listed = source.models.first(where: { $0.selection == selection }) else {
            return Localized.text("%@ with %@", source.name, ServerLabel.agent(source.backend))
        }
        return engineWords(listed, on: source)
    }

    /// Whether an offer's own catalog entry says anything about the model beyond its name. The
    /// gateway that bothered to describe capabilities and effort levels is the one the folded row
    /// should speak for.
    private static func described(_ offer: ModelOffer) -> Bool {
        offer.model.capabilities != nil || !(offer.model.variants ?? []).isEmpty
    }

    /// What makes two catalog rows one model. An agent's models are one where the agent is the
    /// same and the name is, with the gate it is served through, a snapshot's date and the word
    /// for how it is served taken off: DeepSeek V4 Pro through DeepSeek's key, through a plan and
    /// through a gateway, dated or not, free or in preview, is one model with that many doors.
    private static func identity(_ model: ModelInfo) -> String {
        if model.agentName != nil { return agentScope(model) + agentTokens(model).joined() }
        let scope = ProviderIdentity.isLocal(model.providerID) ? "local:" : "hosted:"
        let name = ModelNeedles.tokens(model.name).joined()
        guard name.isEmpty else { return scope + name }
        return scope + ModelNeedles.tokens(bareID(model.id)).joined()
    }

    /// The agent and the side of the wire an agent's model is on: two models are never one across
    /// either.
    private static func agentScope(_ model: ModelInfo) -> String {
        "agent:\(model.providerID):" + (ModelOffer(model: model).isLocal ? "local:" : "")
    }

    /// The words an agent's model is told from another by.
    private static func agentTokens(_ model: ModelInfo) -> [String] {
        let name = ModelGate.bareName(model)
        return modelTokens(name.isEmpty ? ModelGate.bareID(model) : name)
    }

    /// The key every catalog row folds under, in catalog order. Names decide first
    /// (``identity(_:)``), and two things a name cannot say are then read off the catalog itself:
    /// a row whose id is another row's id with a serving tag on it (`…-a55b:free` beside
    /// `…-a55b`) is that row however the gateway shortened its name, and a model listed without
    /// its size is the sized release where exactly one is listed (``sizeless(_:)``).
    private static func keys(of models: [ModelInfo]) -> [String] {
        let named = models.map(identity)
        var keys = named
        var listed: [String: String] = [:]
        for (model, key) in zip(models, keys) {
            let address = model.providerID + "\u{1}" + model.id.lowercased()
            if listed[address] == nil { listed[address] = key }
        }
        for (index, model) in models.enumerated() where model.agentName != nil {
            guard let plain = untagged(model.id.lowercased()),
                let key = listed[model.providerID + "\u{1}" + plain]
            else { continue }
            keys[index] = key
        }
        let own = zip(models, zip(named, keys)).filter { $0.1.0 == $0.1.1 }.map { ($0.0, $0.1.0) }
        let joins = sizeless(own)
        return keys.map { joins[$0] ?? $0 }
    }

    /// An id without the tag that says how it is served (`:free`, `:tee`), or nil when it has none.
    private static func untagged(_ id: String) -> String? {
        guard let colon = id.lastIndex(of: ":"), servingWords.contains(String(id[id.index(after: colon)...]))
        else { return nil }
        return String(id[..<colon])
    }

    /// The keys that join another because they are the same release said without its size:
    /// Ollama's `nemotron-3-ultra` is the gateway's Nemotron 3 Ultra 550B A55B, and
    /// `mistral-large-3:675b` is Mistral Large 3. Only where one agent lists exactly one release
    /// the shorter name could mean; a line with a 27B and a 35B keeps its bare name apart. Takes
    /// the rows that fold under their own name, each with its key.
    private static func sizeless(_ rows: [(ModelInfo, String)]) -> [String: String] {
        var stems: [String: (scope: String, tokens: [String])] = [:]
        var shelves: [String: [String]] = [:]
        for (model, key) in rows where model.agentName != nil && stems[key] == nil {
            let stem = (scope: agentScope(model), tokens: agentTokens(model))
            stems[key] = stem
            shelves[stem.scope + (stem.tokens.first ?? ""), default: []].append(key)
        }
        var joins: [String: String] = [:]
        for shelf in shelves.values where shelf.count > 1 {
            for key in shelf {
                guard let stem = stems[key] else { continue }
                let fuller = shelf.filter { other in
                    guard let longer = stems[other]?.tokens, longer.count > stem.tokens.count,
                        longer.starts(with: stem.tokens)
                    else { return false }
                    return isSize(longer[stem.tokens.count...])
                }
                if fuller.count == 1 { joins[key] = fuller[0] }
            }
        }
        return joins
    }

    /// Whether the words a longer name adds are a model's size and nothing else: `550B`, `24B`,
    /// the active share `A55B`, as ``ModelNeedles/tokens(_:)`` splits them (a number apart from the
    /// letters around it). One number to a size, so a version before a size (`3 675B`) is not one.
    private static func isSize(_ words: ArraySlice<String>) -> Bool {
        var rest = words
        var sizes = 0
        while !rest.isEmpty {
            if rest.first == "a" { rest = rest.dropFirst() }
            guard rest.count >= 2, rest[rest.startIndex].allSatisfy(\.isNumber),
                ["b", "m", "t"].contains(rest[rest.startIndex + 1])
            else { return false }
            rest = rest.dropFirst(2)
            sizes += 1
        }
        return sizes > 0
    }

    /// A name's words without the stamp of a snapshot: a run of four digits or more is a date or
    /// a build (`0813`, `20261017`), which tells a release from its alias and not one model from
    /// another. A plus is a word, so "Command A+" is not "Command A". A name that is nothing but
    /// such a stamp keeps it.
    static func spokenTokens(_ name: String) -> [String] {
        let all = ModelNeedles.tokens(name.replacingOccurrences(of: "+", with: " plus "))
        let kept = all.filter { !($0.count >= 4 && $0.allSatisfy(\.isNumber)) }
        return kept.isEmpty ? all : kept
    }

    /// The words for how a model is served rather than which model it is: a free tier, a host
    /// that runs it in an enclave, a release still in preview, the alias for whatever is newest.
    /// A gateway lists each as a model of its own, and each is the same model through one more
    /// door.
    static let servingWords: Set<String> = ["free", "tee", "preview", "latest", "exp", "experimental", "cloud"]

    /// A name's words with the stamp and the serving words taken off, which is what one model is
    /// told from another by. A name that is nothing else keeps them.
    static func modelTokens(_ name: String) -> [String] {
        let spoken = spokenTokens(name)
        let kept = spoken.filter { !servingWords.contains($0) }
        return kept.isEmpty ? spoken : kept
    }

    /// Whether an agent's model is the same model served another way: its id says free, preview
    /// or latest where the plain release says nothing.
    private static func isVariant(_ model: ModelInfo) -> Bool {
        let id = ModelGate.bareID(model)
        return modelTokens(id).count < spokenTokens(id).count
    }

    /// Whether an agent's model is a dated snapshot rather than the alias that follows the line.
    private static func isDated(_ model: ModelInfo) -> Bool {
        let id = ModelGate.bareID(model)
        return spokenTokens(id).count < ModelNeedles.tokens(id).count
    }

    /// The part of an id that names the model: gateways prefix their own vendor path, Ollama tags
    /// a revision, and a dated release carries the date — none of which distinguish the model from
    /// itself reached elsewhere.
    static func bareID(_ raw: String) -> String {
        let unlisted = ModelNeedles.tuple(raw)?.model ?? raw
        var id = unlisted.split(separator: "/").last.map(String.init) ?? unlisted
        if let colon = id.firstIndex(of: ":") {
            let tag = String(id[id.index(after: colon)...]).lowercased()
            if tag == "latest" { id = String(id[..<colon]) }
        }
        let parts = id.split(separator: "-")
        if let last = parts.last, last.count == 8, last.allSatisfy(\.isNumber) {
            id = parts.dropLast().joined(separator: "-")
        }
        return id
    }

    /// The quick menu's answer, over every server you have: what this chat runs, then your stars,
    /// then what you reached for lately — and nothing else. A menu is a record of the person's own
    /// reaching, so it is exactly as long as that record: padding the remaining slots with whatever
    /// the machines happen to run themselves buried two models somebody uses under six they never
    /// picked, and made the same model appear twice because a second server also offers it. The
    /// full directory is one row away and is where a model nobody has picked yet is found. The
    /// same order the full directory opens on, cut to menu length — two surfaces, one list.
    public static func shortlist(
        sources: [ModelSource], selected: ModelSelection?, limit: Int = 8,
        recents: [ModelSelection] = RecentModelsStore.all(),
        favorites: [ModelSelection] = ModelFavoritesStore.all()
    ) -> [ModelCandidate] {
        shortlistEntries(
            sources: sources, selected: selected, limit: limit, recents: recents,
            favorites: favorites
        ).map(\.candidate)
    }

    /// The same shortlist, each row carrying the door it was remembered through. A recent or a star
    /// is a selection — a model *and* the provider it went through — and a row that answered with
    /// the folded candidate's preferred door instead would move the bill on a re-pick nobody asked
    /// to move.
    public static func shortlistEntries(
        sources: [ModelSource], selected: ModelSelection?, limit: Int = 8,
        recents: [ModelSelection] = RecentModelsStore.all(),
        favorites: [ModelSelection] = ModelFavoritesStore.all(),
        excluding skip: (ModelCandidate) -> Bool = { _ in false }
    ) -> [ModelMenuEntry] {
        let candidates = sources.flatMap { fold(source: $0, preferred: selected) }
        var result: [ModelMenuEntry] = []
        func admit(_ candidate: ModelCandidate?, _ door: ModelSelection?) {
            guard let candidate, result.count < limit, !skip(candidate),
                !result.contains(where: { $0.candidate.id == candidate.id })
            else { return }
            result.append(ModelMenuEntry(candidate: candidate, selection: door ?? candidate.selection))
        }
        if let selected {
            admit(candidates.first { !$0.isElsewhere && $0.carries(selected) }, selected)
        }
        for selection in favorites { admit(candidates.first { $0.carries(selection) }, selection) }
        for selection in recents { admit(candidates.first { $0.carries(selection) }, selection) }
        if result.isEmpty { seedUntouched(candidates) { admit($0, nil) } }
        return result
    }

    /// What a menu offers a device that has picked nothing yet. There is no history to show and an
    /// empty menu teaches nothing, so it opens on the models the machines run themselves — the ones
    /// that cost nothing to try — one per model rather than one per server offering it. A fleet
    /// that runs nothing itself (a Claude bridge serves only Anthropic's models) opens on the aimed
    /// machine's own catalog instead, because a menu holding nothing but "Server default" read as
    /// a machine with no models at all.
    private static func seedUntouched(
        _ candidates: [ModelCandidate], admit: (ModelCandidate?) -> Void
    ) {
        var seen: Set<String> = []
        for candidate in candidates where candidate.isLocal {
            guard seen.insert(candidate.name.lowercased()).inserted else { continue }
            admit(candidate)
        }
        guard seen.isEmpty else { return }
        for candidate in candidates where !candidate.isElsewhere { admit(candidate) }
    }

    public static func shortlist(
        _ models: [ModelInfo], selected: ModelSelection?, limit: Int = 8,
        recents: [ModelSelection] = RecentModelsStore.all()
    ) -> [ModelCandidate] {
        let candidates = fold(models, preferred: selected)
        guard candidates.count > limit else { return candidates }
        var result: [ModelCandidate] = []
        if let selected, let match = candidates.first(where: { $0.carries(selected) }) {
            result.append(match)
        }
        for selection in recents {
            guard result.count < limit,
                let match = candidates.first(where: { $0.carries(selection) }),
                !result.contains(where: { $0.id == match.id })
            else { continue }
            result.append(match)
        }
        return result
    }
}
