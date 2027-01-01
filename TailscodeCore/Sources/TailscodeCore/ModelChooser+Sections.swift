import CodingAgentKit
import Foundation

extension ModelChooser {
    /// The keys of every model that wears a lit star: a bare star, or a pair at any level.
    var pinnedKeys: Set<String> {
        favoriteKeys.union(pins.map(\.selection.rawValue))
    }

    /// The levels one row's model takes, read the way the composer reads them.
    private func options(of row: ModelChooserRow, agentOptions: [String]) -> [String] {
        let model: ModelInfo?
        switch row.kind {
        case .auto: return []
        case .candidate(let candidate): model = candidate.primary.model
        case .alternate(_, let offer): model = offer.model
        case .literal: model = nil
        }
        return ModelEffort.options(
            models: model.map { [$0] } ?? [], selection: row.selection, agentOptions: agentOptions)
    }

    /// The facts every row carries beyond its words: the level a pick would run at, the chip, the
    /// pin its star toggles, and the word for where it runs. A Pinned row arrives with its own
    /// reading and pin already set, because its level is the pair's rather than the aim's.
    func decorated(
        _ row: ModelChooserRow, pinned keys: Set<String>, memo: inout RowMemo
    ) -> ModelChooserRow {
        var row = row
        row.chip = memo.chip(for: row.selection) {
            ModelBadge.chip(selection: $0, effort: nil, index: catalogIndex)
        }
        row.place = place(of: row)
        guard row.pair == nil else { return row }
        guard let selection = row.selection else { return row }
        if let aim {
            let options = options(of: row, agentOptions: aim.agentOptions)
            row.reading = row.isSelected
                ? ModelRowLevel.of(
                    level: ModelEffort.surviving(aim.effort, options: options), asked: aim.effort,
                    moved: false, options: options)
                : memo.carried(aim.effort, options: options)
        }
        let level: PresetEffort = row.reading.map { $0.level.map(PresetEffort.level) ?? .server } ?? .keep
        row.isPinned = keys.contains(selection.rawValue)
        row.pinning = RowPinning(
            isPinned: row.isPinned, level: level,
            preset: ModelPreset(selection: selection, effort: level))
        return row
    }

    private func place(of row: ModelChooserRow) -> String? {
        if row.isAuto { return nil }
        if row.isElsewhere { return Localized.text("on %@", row.serverName) }
        switch row.kind {
        case .candidate(let candidate) where candidate.isLocal: return Localized.text("local")
        case .alternate(_, let offer) where offer.isLocal: return Localized.text("local")
        default: return nil
        }
    }

    /// The models this machine published lately on a line the person uses, ahead of everything:
    /// the one time a list should lead with something the person has not chosen is when it is
    /// the newer version of what they did choose.
    func newSection(in mine: [ModelCandidate]) -> [ModelChooserSection] {
        let fresh = arrivals[machine] ?? []
        guard !fresh.isEmpty else { return [] }
        var seen = Set<String>()
        let picked = fresh.compactMap { raw -> ModelCandidate? in
            guard let selection = ModelSelection(string: raw),
                let candidate = mine.first(where: { $0.carries(selection) }),
                seen.insert(candidate.id).inserted
            else { return nil }
            return candidate
        }
        guard !picked.isEmpty else { return [] }
        return [
            ModelChooserSection(
                id: "·new", title: Localized.text("New"),
                detail: Localized.text("Newer than models you use"),
                rows: picked.flatMap { rows(for: $0, section: "·new", highlight: []) })
        ]
    }

    /// The pinned pairs the shown machine can run, one row each at the pair's own level, ahead of
    /// everything else: a pair is a decision already made, and the list should open on it. A pair
    /// that lives on another machine is not listed here — this list is one machine's catalog.
    func pinnedSection(in mine: [ModelCandidate]) -> [ModelChooserSection] {
        guard let shown else { return [] }
        var rows: [ModelChooserRow] = []
        var seen: Set<String> = []
        for pin in pins {
            guard let resolved = ModelPresetCycle.resolve(pin, on: shown),
                let candidate = mine.first(where: { $0.carries(resolved.selection) }),
                let offer = candidate.offer(for: resolved.selection),
                seen.insert(resolved.id).inserted
            else { continue }
            let leading = candidate.offering(
                [offer] + candidate.offers.filter { $0.selection != offer.selection })
            let options = ModelEffort.options(
                models: [offer.model], selection: offer.selection,
                agentOptions: aim?.agentOptions ?? [])
            let reading: ModelRowLevel?
            switch pin.effort {
            case .server: reading = ModelRowLevel.of(level: nil, asked: nil, moved: false, options: options)
            case .level(let level): reading = ModelRowLevel.carried(level, options: options)
            case .keep: reading = aim.flatMap { ModelRowLevel.carried($0.effort, options: options) }
            }
            let running = aim.map {
                !candidate.isElsewhere && resolved.matches(model: selected, effort: $0.effort)
            } ?? false
            var row = ModelChooserRow(
                kind: .candidate(leading), profileID: candidate.profileID,
                serverName: candidate.serverName, isElsewhere: candidate.isElsewhere,
                sectionID: ModelChooser.pinnedID, title: candidate.name,
                detail: detail(for: leading, namesProvider: true), highlight: [],
                facts: ModelFact.of(leading, policy: policy), isSelected: running,
                isExpanded: false, canExpand: false, isNested: false,
                wall: walls[offer.selection.rawValue], isPinned: true)
            row.reading = reading
            row.pinning = RowPinning(isPinned: true, level: pin.effort, preset: pin)
            row.pair = resolved
            rows.append(row)
        }
        guard !rows.isEmpty else { return [] }
        return [
            ModelChooserSection(
                id: ModelChooser.pinnedID, title: Localized.text("Pinned"),
                detail: Localized.text("A model and a level together"), rows: rows)
        ]
    }

    /// What is yours on this machine, in one short section: the model this chat runs, named
    /// rather than implied by a tick somewhere down the page; the ones you starred; the ones you
    /// reached for lately; and the server's own default, which is a real answer. Three headings
    /// used to say this — Current, Pinned, Recent — and a person opening the list read three
    /// headings before the first model they had not already chosen.
    func yoursSection(
        in mine: [ModelCandidate], covered: Set<String> = [], runningCovered: Bool = false
    ) -> [ModelChooserSection] {
        var picked: [ModelCandidate] = []
        var seen = Set<String>()
        func admit(_ candidate: ModelCandidate?) {
            guard let candidate, picked.count < Self.yoursLimit, seen.insert(candidate.id).inserted
            else { return }
            picked.append(candidate)
        }
        if !runningCovered, let selected,
            let inUse = mine.first(where: { !$0.isElsewhere && $0.carries(selected) })
        {
            admit(inUse)
        }
        seen.formUnion(covered)
        for favorite in favorites { admit(mine.first { $0.carries(favorite) }) }
        for recent in recents.prefix(Self.recentLimit) { admit(mine.first { $0.carries(recent) }) }
        var rows = picked.flatMap { self.rows(for: $0, section: ModelChooser.yoursID, highlight: []) }
        if allowsServerDefault, let current, current.profileID == machine {
            rows.append(
                ModelChooserRow(
                    kind: .auto, profileID: current.profileID, serverName: current.name,
                    isElsewhere: false, sectionID: ModelChooser.yoursID,
                    title: Localized.text("Server default"),
                    detail: Localized.text("Whatever this server runs"), highlight: [],
                    facts: [], isSelected: selected == nil, isExpanded: false, canExpand: false,
                    isNested: false, wall: nil))
        }
        guard !rows.isEmpty else { return [] }
        return [
            ModelChooserSection(
                id: ModelChooser.yoursID, title: Localized.text("Yours"),
                detail: Localized.text("Running, starred, recent"), rows: rows)
        ]
    }

    /// What runs on the machine's own hardware, as a section rather than a badge. Where a model
    /// runs is the whole difference between two models of the same name, so the local ones are
    /// listed here and only here — a family heading never mixes a model on your GPU with one on
    /// somebody's cloud.
    func localSection(from matches: [(ModelCandidate, [Int])]) -> [ModelChooserSection] {
        let local = matches.filter { $0.0.isLocal }
        guard !local.isEmpty else { return [] }
        let folds = query.isEmpty && local.count > Self.localFoldFrom
        let shut = folds && collapsed.contains(Self.localID)
        let title = shownMachine.map { machine in
            showsMachines
                ? Localized.text("On %@", machine.title) : Localized.text("On this machine")
        } ?? Localized.text("On this machine")
        return [
            ModelChooserSection(
                id: Self.localID, title: title,
                detail: Localized.text("Runs on the server's own hardware"),
                rows: shut
                    ? []
                    : local.flatMap {
                        rows(for: $0.0, section: Self.localID, highlight: $0.1, namesLocal: false)
                    },
                canCollapse: folds, isCollapsed: shut, count: local.count)
        ]
    }

    /// A query is asked of the machine that is showing, and answered from the others too — under
    /// their own heading, with the machine named on each row, because a person who typed a name
    /// wants to know it exists somewhere more than they want the tab respected.
    func elsewhereSection() -> [ModelChooserSection] {
        guard !query.isEmpty, showsMachines else { return [] }
        let others = candidates.filter { $0.profileID != machine }
        let found = matches(in: others)
        guard !found.isEmpty else { return [] }
        let servers = Set(found.map { $0.0.profileID })
        return [
            ModelChooserSection(
                id: "·elsewhere", title: Localized.text("On other servers"),
                detail: Self.serverCount(servers.count),
                rows: found.flatMap {
                    asksOnlyForFree
                        ? freeRows(for: $0.0, section: "·elsewhere", namesMachine: true)
                        : rows(for: $0.0, section: "·elsewhere", highlight: $0.1, namesMachine: true)
                })
        ]
    }

    /// A catalog is a shortlist where the server will take any name, so a word it does not contain
    /// is not necessarily a mistake — it may be the model that shipped this morning, a dated
    /// release, or a context variant. The list says so and offers to use it rather than shrugging.
    func literalSections() -> [ModelChooserSection] {
        let typed = query.trimmingCharacters(in: .whitespaces)
        guard typed.count > 1, !typed.contains(" ") else { return [] }
        let takers = sources.filter { source in
            guard source.acceptsAnyModelID else { return false }
            return !source.models.contains { $0.id.lowercased() == typed.lowercased() }
        }
        guard !takers.isEmpty else { return [] }
        let rows = takers.map { source in
            ModelChooserRow(
                kind: .literal(
                    ModelSelection(providerID: source.literalProviderID, modelID: typed)),
                profileID: source.profileID, serverName: source.name,
                isElsewhere: !source.isCurrent, sectionID: "·literal",
                title: typed,
                detail: source.isCurrent
                    ? Localized.text("Hand this name to the CLI as it is")
                    : Localized.text("Hand this name to %@ as it is", source.name),
                highlight: [], facts: source.isCurrent ? [] : [.server(source.name)],
                isSelected: false, isExpanded: false, canExpand: false, isNested: false,
                wall: nil)
        }
        return [
            ModelChooserSection(
                id: "·literal", title: Localized.text("Not in the catalog"),
                detail: Localized.text("Use it anyway"), rows: rows)
        ]
    }

    func rows(
        for candidate: ModelCandidate, section: String, highlight: [Int],
        namesProvider: Bool = true, namesLocal: Bool = true, namesMachine: Bool = false,
        namesGate: Bool = true
    ) -> [ModelChooserRow] {
        var result = [
            row(
                for: candidate, section: section, highlight: highlight,
                namesProvider: namesProvider, namesLocal: namesLocal, namesMachine: namesMachine,
                namesGate: namesGate)
        ]
        guard expanded.contains(candidate.id) else { return result }
        result += candidate.offers.map { offer in
            ModelChooserRow(
                kind: .alternate(candidate, offer), profileID: candidate.profileID,
                serverName: candidate.serverName, isElsewhere: candidate.isElsewhere,
                sectionID: section,
                title: offer.doorName,
                detail: ModelGate.bareID(offer.model), highlight: [],
                facts: offer.isLocal ? [.local] : [],
                isSelected: !candidate.isElsewhere && selected == offer.selection,
                isExpanded: false, canExpand: false,
                isNested: true,
                wall: walls[offer.selection.rawValue],
                isPinned: favoriteKeys.contains(offer.selection.rawValue))
        }
        return result
    }

    private func row(
        for candidate: ModelCandidate, section: String, highlight: [Int],
        namesProvider: Bool, namesLocal: Bool, namesMachine: Bool, namesGate: Bool = true
    ) -> ModelChooserRow {
        ModelChooserRow(
            kind: .candidate(candidate), profileID: candidate.profileID,
            serverName: candidate.serverName, isElsewhere: candidate.isElsewhere,
            sectionID: section, title: candidate.name,
            detail: detail(for: candidate, namesProvider: namesProvider, namesGate: namesGate),
            highlight: highlight,
            facts: ModelFact.of(
                candidate, policy: policy, namesLocal: namesLocal, namesMachine: namesMachine),
            isSelected: !candidate.isElsewhere && candidate.carries(selected),
            isExpanded: expanded.contains(candidate.id),
            canExpand: candidate.offers.count > 1, isNested: false,
            wall: walls[candidate.selection.rawValue],
            isPinned: favoriteKeys.contains(candidate.selection.rawValue))
    }

    /// Under the name: who runs it, and the id the server actually knows it by — the one string
    /// that settles which of two similarly named models this is.
    ///
    /// Both halves are dropped when they say nothing. A house that runs every model under a heading
    /// names itself under every row for no reason — *Anthropic* six times down the Claude section is
    /// the heading again in smaller type — and an id that is only the name with the spaces taken
    /// out (`Opus` over `opus`) is a second line for a row that has one thing to say. What is left
    /// is a name alone, which is what most rows should have been all along.
    ///
    /// A folded row names the door a pick would go through and counts the rest — `Anthropic +1` —
    /// which used to be a pill on the right; the list of them is one keystroke below the row.
    private func detail(
        for candidate: ModelCandidate, namesProvider: Bool, namesGate: Bool = true
    ) -> String {
        var parts: [String] = []
        let folded = candidate.offers.count > 1
        let names = showsProviders && namesProvider
        let door = doorWords(
            candidate.primary, namesProvider: names || candidate.isLocal, folded: folded,
            namesGate: namesGate)
        if folded {
            parts.append((door.isEmpty ? "" : door + " ") + "+\(candidate.offers.count - 1)")
        } else if !door.isEmpty {
            parts.append(door)
        }
        let id = ModelGate.bareID(candidate.primary.model)
        if !folded, Self.saysMoreThanTheName(id, name: candidate.name) { parts.append(id) }
        return parts.joined(separator: "  ·  ")
    }

    /// Who runs a row, in as few words as tell it from its neighbours. A provider is named where
    /// the list mixes providers. A model an agent hosts names the agent on the same terms, and
    /// after it the gate inside the agent — "opencode · OpenCode Go" — where the agent has more
    /// than one, or where the row is folded and the gate is what its count is counting.
    private func doorWords(
        _ offer: ModelOffer, namesProvider: Bool, folded: Bool, namesGate: Bool
    ) -> String {
        guard offer.model.agentName != nil else {
            return namesProvider || folded ? offer.providerName : ""
        }
        var words = namesProvider && door != offer.providerID ? [offer.providerName] : []
        if let gate = offer.gate, namesGate, !doorIsGate,
            folded || gatedAgents.contains(offer.providerID)
        {
            words.append(gate.title)
        }
        return words.joined(separator: " · ")
    }

    /// Whether an id distinguishes the model from its own name — a gateway path, a revision tag, a
    /// dated release or a different word entirely, rather than the name respelled. A row with two
    /// doors spends its second line naming them instead: each door's own id is one keystroke away
    /// under the row, and a line that tried to carry both is a line that carries neither.
    static func saysMoreThanTheName(_ id: String, name: String) -> Bool {
        let spoken = ModelNeedles.tokens(name).joined()
        return ModelNeedles.tokens(id).joined() != spoken
            && ModelNeedles.tokens(ModelNeedles.lastSegment(id)).joined() != spoken
    }
}

/// What dressing a row works out that hundreds of rows share: a model's chip, the same for as
/// long as the catalog is, and the level a ladder carries the aim onto, the same for every row
/// with that ladder, and which models a newer release retired. Kept between rebuilds so a
/// keystroke dresses from it rather than again.
///
/// A memo is not part of what a chooser shows, so two choosers are equal whatever each has
/// remembered.
struct RowMemo: Equatable {
    private var chips: [String: ModelChip?] = [:]
    private var levels: [LevelKey: ModelRowLevel?] = [:]
    private var retiredFor: RetiredKey?
    private var retired: Set<String> = []

    private struct LevelKey: Hashable {
        let asked: String?
        let options: [String]
    }

    mutating func chip(
        for selection: ModelSelection?, _ make: (ModelSelection?) -> ModelChip?
    ) -> ModelChip? {
        let key = selection?.rawValue ?? ""
        if let known = chips[key] { return known }
        let made = make(selection)
        chips[key] = made
        return made
    }

    mutating func carried(_ asked: String?, options: [String]) -> ModelRowLevel? {
        let key = LevelKey(asked: asked, options: options)
        if let known = levels[key] { return known }
        let made = ModelRowLevel.carried(asked, options: options)
        levels[key] = made
        return made
    }

    private struct RetiredKey: Equatable {
        let machine: String
        let door: String?
        let kept: Set<String>
    }

    /// The models a newer release retired on one machine through one door, worked out again
    /// only when the machine, the door or what the person keeps changes, never for a keystroke.
    mutating func retired(
        machine: String, door: String?, kept: Set<String>, _ make: () -> Set<String>
    ) -> Set<String> {
        let key = RetiredKey(machine: machine, door: door, kept: kept)
        if retiredFor == key { return retired }
        retired = make()
        retiredFor = key
        return retired
    }

    static func == (_: RowMemo, _: RowMemo) -> Bool { true }
}
