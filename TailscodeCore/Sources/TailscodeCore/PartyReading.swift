import CodingAgentKit
import Foundation

/// One of the six balls as a client draws it: everything a card says, decided here so the phone's
/// sheet and the desktops' popover can never disagree about one slot.
///
/// A card says three things and never one of them twice: what (`title`), where (`place`) and how
/// hard (`level`). `note` is the one thing that would stop a take, said in place of nothing.
public struct PartyCard: Sendable, Hashable, Identifiable {
    public let slot: Int
    public let preset: ModelPreset?
    public let name: String?
    public let modelWord: String
    public let title: String
    public let subtitle: String
    public let chip: ModelChip?
    public let bars: Int
    public let takesLevels: Bool
    public let machine: String?
    /// The server that runs this slot, named whether or not it is the one the surface is aimed at:
    /// `machine` is what a take would move the work to and is empty on the server in hand, this is
    /// where the slot lives — the server it was filed on — and it is empty only when no server has
    /// the model. A take of a slot filed elsewhere may still stay in the chat in hand; `machine`
    /// being empty says so, and `runsNow` marks that server in the list the route is changed in.
    public let server: String?
    /// The door a take goes through — the subscription, key or gateway that runs and bills the
    /// model — named only on a server that has more than one, where the same model through two
    /// doors is two accounts. A server with one door has said it by being named.
    public let door: String?
    public let profileID: String?
    public let resolved: ModelPreset?
    public let isInUse: Bool
    public let isAway: Bool
    /// Whether the account that pays for the model has used up a window that is in front of it, so a
    /// take would be refused; the peek says which window and when it opens.
    public let isSpent: Bool
    /// Whether the server answered its last ask: empty while nobody asked.
    public let serverAnswers: Bool?
    public let spoken: String
    /// Where a take runs, on one line that wraps between its parts: the model's own word first
    /// when the card wears a name the person gave it, then the server, then the door when the
    /// server has several. For a model no server has, the sentence that says so.
    public let place: String
    /// How hard a take asks the model to think, in a word: one of its levels, the server deciding,
    /// or the level the chat already holds. Nil for a model that takes no level.
    public let level: String?
    /// The one thing standing between a press and a take, when there is one.
    public let note: String?
    /// The server the slot was filed on; nil for one that follows the person's use.
    public let home: String?
    /// Every server that could run this slot, with how much each has been used, for the list a
    /// person changes the route from. One entry or none where there is nothing to choose.
    public let routes: [ModelRoute]
    /// Whether the server the card names is the one the surface is aimed at: the slot lives here.
    /// A take of it may still stay in the chat in hand on another machine that runs the same agent
    /// through the same door, which is what `machine` being empty says.
    public let isHere: Bool
    /// The mark of the company that makes the model, or nothing for one nobody here can place.
    public let mark: MarkLook?

    init(
        slot: Int, preset: ModelPreset?, name: String?, modelWord: String, title: String,
        subtitle: String, chip: ModelChip?, bars: Int, takesLevels: Bool, machine: String?,
        server: String?, door: String?, profileID: String?, resolved: ModelPreset?, isInUse: Bool,
        isAway: Bool, isSpent: Bool, serverAnswers: Bool?, spoken: String, place: String = "",
        level: String? = nil, note: String? = nil, home: String? = nil, routes: [ModelRoute] = [],
        isHere: Bool = false, mark: MarkLook? = nil
    ) {
        self.slot = slot
        self.preset = preset
        self.name = name
        self.modelWord = modelWord
        self.title = title
        self.subtitle = subtitle
        self.chip = chip
        self.bars = bars
        self.takesLevels = takesLevels
        self.machine = machine
        self.server = server
        self.door = door
        self.profileID = profileID
        self.resolved = resolved
        self.isInUse = isInUse
        self.isAway = isAway
        self.isSpent = isSpent
        self.serverAnswers = serverAnswers
        self.spoken = spoken
        self.place = place
        self.level = level
        self.note = note
        self.home = home
        self.routes = routes
        self.isHere = isHere
        self.mark = mark
    }

    public var id: Int { slot }
    public var isHollow: Bool { preset == nil }
    public var chord: Int { slot + 1 }
    /// Whether there is another server this slot could run on.
    public var hasRoutes: Bool { routes.count > 1 }
    /// Whether the slot is filed on the server of this route.
    public func isFiled(on route: ModelRoute) -> Bool { home == route.profileID }
    /// Whether a take runs on the server of this route without the slot being filed there: the
    /// server it follows the person's use to, or the chat in hand keeping a model it runs itself
    /// while the slot is filed elsewhere.
    public func runsNow(on route: ModelRoute) -> Bool {
        route.profileID == profileID && !isFiled(on: route)
    }

    public static func hollow(_ slot: Int) -> PartyCard {
        PartyCard(
            slot: slot, preset: nil, name: nil, modelWord: "", title: "", subtitle: "", chip: nil,
            bars: 0, takesLevels: false, machine: nil, server: nil, door: nil, profileID: nil,
            resolved: nil, isInUse: false, isAway: false, isSpent: false, serverAnswers: nil,
            spoken: Localized.text("Slot %d, empty", slot + 1), place: "", level: nil, note: nil,
            home: nil, routes: [])
    }
}

/// A model used lately that is not in the party, for the rows under the grid.
public struct PartyRecent: Sendable, Hashable, Identifiable {
    public let selection: ModelSelection
    public let word: String
    public let chip: ModelChip?
    public let profileID: String
    public let machine: String?
    /// The server that runs it, named whether or not it is the one in hand.
    public let server: String
    /// The door a pick goes through, named only on a server that has more than one.
    public let door: String?
    public let serverAnswers: Bool?
    /// The model as a row names it: the catalog's own name where it has one.
    public let title: String
    /// The level a pick of it would run at, carried from the chat's own; nil where it takes none.
    public let level: String?
    public let bars: Int
    /// The mark of the company that makes the model.
    public let mark: MarkLook?

    public var id: String { profileID + "·" + selection.rawValue }

    /// Where a pick of it runs, on one line: the server, then the door when it has several.
    public var place: String { ModelRoute.place(server: server, door: door) }

    public var pick: ModelPick {
        ModelPick(
            profileID: profileID, selection: selection, isElsewhere: machine != nil,
            serverName: machine ?? server, modelName: word)
    }
}

/// What the chat in hand runs right now, for the bar the party leads with: the model, where it
/// runs, and every level it takes with the one in force lit, so "which model and how hard" are
/// read and changed in one place.
public struct PartyNow: Sendable, Hashable {
    public let title: String
    public let chip: ModelChip?
    public let place: String
    /// The levels the model takes, coldest first, the server's own choice last. Empty where the
    /// model takes none.
    public let rungs: [EffortRung]
    /// The rung in force, by its id.
    public let rung: String?
    /// The slot that holds exactly this model at this level, when one does.
    public let slot: Int?
    public let spoken: String

    public var takesLevels: Bool { !rungs.isEmpty }
}

public enum PartyReading {
    /// The six cards for a surface aimed at the current machine. A slot is named on the server it
    /// was filed on (`ModelRoutes.home`), or where a take of it runs for a slot filed on none:
    /// the server the person uses it on most, with the chat's own server only when that runs the
    /// same agent through the same door (`ModelRoutes.choose`). A slot no server can run is away
    /// without a place to go.
    public static func cards(
        slots: [PartySlot?], sources: [ModelSource], model: ModelSelection?, effort: String?,
        agentOptions: [String], quotas: [UsageQuota] = [],
        uses: (ModelSelection) -> [String: ModelRouteUse] = ModelRouteLedger.uses(of:)
    ) -> [PartyCard] {
        (0..<ModelParty.size).map { index in
            guard index < slots.count, let slot = slots[index] else { return .hollow(index) }
            return card(
                index, slot, sources: sources, model: model, effort: effort,
                agentOptions: agentOptions, quotas: quotas, uses: uses(slot.preset.selection))
        }
    }

    private static func card(
        _ index: Int, _ slot: PartySlot, sources: [ModelSource], model: ModelSelection?,
        effort: String?, agentOptions: [String], quotas: [UsageQuota],
        uses: [String: ModelRouteUse]
    ) -> PartyCard {
        let routes = ModelRoutes.of(slot.preset, among: sources, uses: uses)
        guard let taken = ModelRoutes.choose(routes, home: slot.home),
            let source = sources.first(where: { $0.profileID == taken.profileID })
        else {
            let word = ModelBadge.shortName(
                slot.preset.selection.modelID, catalogName: nil,
                providerID: slot.preset.selection.providerID)
            let nowhere = Localized.text("Not on any machine you have")
            return PartyCard(
                slot: index, preset: slot.preset, name: slot.name, modelWord: word,
                title: slot.name ?? word, subtitle: nowhere,
                chip: ModelBadge.chip(
                    selection: slot.preset.selection, effort: nil, catalog: []),
                bars: 0, takesLevels: false, machine: nil, server: nil, door: nil,
                profileID: nil, resolved: nil, isInUse: false, isAway: true, isSpent: false,
                serverAnswers: nil,
                spoken: spoken(index, slot.name ?? word, word, nil, away: true),
                place: nowhere, level: nil, note: nil, home: slot.home, routes: [],
                mark: MarkLook.maker(of: slot.preset.selection, in: []))
        }
        let shown = Self.shown(routes, filed: slot.home, taken: taken)
        let shownSource = sources.first(where: { $0.profileID == shown.profileID }) ?? source
        let resolved = ModelPreset(selection: taken.selection, effort: slot.preset.effort)
        let shownPreset = ModelPreset(selection: shown.selection, effort: slot.preset.effort)
        let word = ModelBadge.word(for: shownPreset.selection, in: shownSource.models)
        let named = ModelBadge.fullName(for: shownPreset.selection, in: shownSource.models)
        let options = ModelEffort.ladder(
            models: shownSource.models, selection: shownPreset.selection,
            agent: shownSource.backend, agentOptions: agentOptions)
        let asked = resolved.asks(current: effort)
        let face = ModelDial.face(modelWord: word, effort: asked, options: options)
        let takesLevels = ModelEffort.isOffered(options: options)
        let levelWord: String?
        switch resolved.effort {
        case .keep: levelWord = takesLevels ? Localized.text("your level") : nil
        case .server: levelWord = takesLevels ? Localized.text("server decides") : nil
        case .level:
            levelWord = takesLevels
                ? (face.isServer ? Localized.text("server decides") : face.effortWord) : nil
        }
        let title = slot.name ?? named
        let subtitle = subtitle(
            word: word, isNamed: slot.name != nil, door: shown.door, level: levelWord)
        let away = source.isReachable == false
        let machine = elsewhere(taken, on: source)
        let here = taken.keepsChat && shown.profileID == taken.profileID
        let spent = isSpent(resolved.selection, on: source, quotas: quotas)
        let where_ = ModelRoute.place(server: shownSource.title, door: shown.door)
        let place = slot.name == nil ? where_ : unbroken(named) + "\u{00A0}· " + where_
        let note: String?
        if away {
            note = Localized.text("not answering")
        } else if spent {
            note = Localized.text("limit reached")
        } else {
            note = nil
        }
        return PartyCard(
            slot: index, preset: slot.preset, name: slot.name, modelWord: word, title: title,
            subtitle: subtitle,
            chip: ModelBadge.chip(
                selection: shownPreset.selection, effort: nil, catalog: shownSource.models),
            bars: takesLevels && resolved.effort != .keep ? face.heat : 0,
            takesLevels: takesLevels, machine: machine, server: shownSource.title,
            door: shown.door,
            profileID: source.profileID, resolved: resolved,
            isInUse: taken.keepsChat && resolved.matches(model: model, effort: effort),
            isAway: away, isSpent: spent, serverAnswers: shownSource.isReachable,
            spoken: spoken(
                index, title, subtitle, machine ?? shownSource.title, here: here, away: away,
                spent: spent),
            place: place, level: levelWord, note: note, home: slot.home, routes: routes,
            isHere: here, mark: MarkLook.maker(of: shownPreset.selection, in: shownSource.models))
    }

    /// Where a take of this route leaves the chat in hand for, or nothing when it stays: another
    /// machine by its name, and the chat's own machine with the agent that runs the model when
    /// the chat is with another one.
    static func elsewhere(_ route: ModelRoute, on source: ModelSource) -> String? {
        if route.keepsChat { return nil }
        return source.isCurrent ? ModelChooser.engineWords(route.selection, on: source) : source.title
    }

    /// The route a surface says a slot is on: the server it was filed on while that server still
    /// runs the model, so filing a slot elsewhere is something the person sees, and where a take
    /// of it runs for a slot filed on none. The name, the door and the levels are read from here
    /// while `profileID` and `machine` keep saying where a take runs.
    static func shown(_ routes: [ModelRoute], filed: String?, taken: ModelRoute) -> ModelRoute {
        guard let filed else { return taken }
        return routes.first(where: { $0.profileID == filed }) ?? taken
    }

    /// The door a selection goes through on a server, or nothing on a server with a single door.
    static func door(of selection: ModelSelection, on source: ModelSource) -> String? {
        ModelDoor.name(
            providerID: selection.providerID, modelID: selection.modelID, in: source.models)
    }

    /// The line a screen reader says under a card's title: which model, through which door, at
    /// which level. A card with no name of its own already wears the model as its title, so where
    /// there is a door to say the line leads with the door instead of saying the model twice.
    static func subtitle(word: String, isNamed: Bool, door: String?, level: String?) -> String {
        let model: String? = isNamed || door == nil ? word : nil
        return facts([model, door.map(unbroken), level].compactMap { $0 })
    }

    /// Facts on one line that may wrap: a line breaks after a dot, never before one and never
    /// inside a door's name, so "OpenCode Go" is not left as "OpenCode" over "Go · high".
    static func facts(_ parts: [String]) -> String {
        parts.joined(separator: "\u{00A0}· ")
    }

    static func unbroken(_ words: String) -> String {
        words.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Whether the account behind the slot's own door is used up. A plan and a free tier fold into
    /// one model and the plan leads, so the slot's door is put first before its wall is read.
    private static func isSpent(
        _ selection: ModelSelection, on source: ModelSource, quotas: [UsageQuota]
    ) -> Bool {
        guard !quotas.isEmpty,
            let candidate = ModelChooser.candidate(
                carrying: selection, on: source, preferred: selection)
        else { return false }
        return ModelChooser.wall(for: candidate, quotas: quotas) != nil
    }

    private static func spoken(
        _ index: Int, _ title: String, _ subtitle: String, _ server: String?, here: Bool = false,
        away: Bool, spent: Bool = false
    ) -> String {
        var parts = [Localized.text("Slot %d", index + 1), title]
        if title != subtitle { parts.append(subtitle) }
        if let server {
            parts.append(
                here ? Localized.text("on %@, where you are", server) : Localized.text("on %@", server))
        }
        if away { parts.append(Localized.text("not answering")) }
        if spent { parts.append(Localized.text("limit reached")) }
        return parts.joined(separator: ", ")
    }

    /// What holding a card shows: the model's own facts from the server the card names, and what a
    /// take would do to the conversation in hand. Empty for a hollow slot and for a model no
    /// server has.
    public static func peek(
        _ card: PartyCard, sources: [ModelSource], selected: ModelSelection?, effort: String?,
        agentOptions: [String], contextTokens: Int?, quotas: [UsageQuota] = []
    ) -> ModelPeekReading? {
        let taken = card.routes.first { $0.profileID == card.profileID }
        let named = taken.map { shown(card.routes, filed: card.home, taken: $0) }
        guard let resolved = card.resolved,
            let source = sources.first(where: { $0.profileID == (named?.profileID ?? card.profileID) }),
            let candidate = ModelChooser.candidate(
                carrying: resolved.selection, on: source, preferred: resolved.selection)
        else { return nil }
        return ModelPeekReading.of(
            candidate, selected: selected, effort: effort, agentOptions: agentOptions,
            agent: source.backend, contextTokens: contextTokens, quotas: quotas,
            server: source.title)
    }

    /// The models used lately that no slot already holds and the chat is not running, as rows:
    /// the ones a machine here runs, each on the server it was picked on. A recent this device
    /// saw no server for is read like a slot that follows the person's use.
    public static func recents(
        slots: [PartySlot?], sources: [ModelSource],
        recent: [ModelSelection] = RecentModelsStore.all(), limit: Int = 3,
        running: ModelSelection? = nil, effort: String? = nil, agentOptions: [String] = [],
        homes: (ModelSelection) -> String? = RecentModelsStore.home(of:),
        uses: (ModelSelection) -> [String: ModelRouteUse] = ModelRouteLedger.uses(of:)
    ) -> [PartyRecent] {
        let held = Set(slots.compactMap { $0?.preset.selection })
        let current = sources.first(where: \.isCurrent)
        var found: [PartyRecent] = []
        for selection in recent where !held.contains(selection) {
            let pair = ModelPreset(selection: selection, effort: .keep)
            let routes = ModelRoutes.of(pair, among: sources, uses: uses(selection))
                .filter { $0.selection == selection }
            guard let taken = ModelRoutes.choose(routes, home: homes(selection)),
                let takeSource = sources.first(where: { $0.profileID == taken.profileID })
            else { continue }
            if selection == running, takeSource.profileID == current?.profileID { continue }
            let shown = Self.shown(routes, filed: homes(selection), taken: taken)
            let source = sources.first(where: { $0.profileID == shown.profileID }) ?? takeSource
            let options = ModelEffort.ladder(
                models: source.models, selection: selection, agent: source.backend,
                agentOptions: agentOptions)
            let carried = ModelEffort.carry(effort, options: options)
            let takes = ModelEffort.isOffered(options: options)
            let word = ModelBadge.word(for: selection, in: source.models)
            let face = ModelDial.face(modelWord: word, effort: carried.level, options: options)
            found.append(
                PartyRecent(
                    selection: selection, word: word,
                    chip: ModelBadge.chip(selection: selection, effort: nil, catalog: source.models),
                    profileID: source.profileID, machine: elsewhere(taken, on: takeSource),
                    server: source.title, door: shown.door,
                    serverAnswers: source.isReachable,
                    title: ModelBadge.fullName(for: selection, in: source.models),
                    level: takes
                        ? (face.isServer ? Localized.text("server decides") : face.effortWord) : nil,
                    bars: takes ? face.heat : 0,
                    mark: MarkLook.maker(of: selection, in: source.models)))
            if found.count == limit { break }
        }
        return found
    }

    /// The bar the party leads with: what the chat in hand runs, where, and its levels.
    public static func now(
        sources: [ModelSource], model: ModelSelection?, effort: String?, agentOptions: [String],
        slots: [PartySlot?] = ModelParty.slots()
    ) -> PartyNow? {
        guard let source = sources.first(where: \.isCurrent) else { return nil }
        let model = model ?? source.onlyModel
        let options = ModelEffort.ladder(
            models: source.models, selection: model, agent: source.backend,
            agentOptions: agentOptions)
        let rungs: [EffortRung] =
            ModelEffort.isOffered(options: options)
            ? Array(ModelDial.rungs(options: options).dropLast().reversed())
                + [ModelDial.rungs(options: options).last].compactMap { $0 }
            : []
        let level = ModelEffort.surviving(effort, options: options)
        let rung = rungs.first { rung in
            switch (rung.level, level) {
            case (nil, nil): return true
            case (let one?, let other?): return EffortVocabulary.same(one, other)
            default: return false
            }
        }
        let slot = slots.firstIndex { $0?.preset.matches(model: model, effort: effort) ?? false }
        guard let model else {
            let title = Localized.text("Server default")
            return PartyNow(
                title: title, chip: nil, place: ModelRoute.place(server: source.title, door: nil),
                rungs: rungs, rung: rung?.id, slot: nil,
                spoken: Localized.text("Now: %@ on %@", title, source.title))
        }
        let title = ModelBadge.fullName(for: model, in: source.models)
        let door = door(of: model, on: source)
        return PartyNow(
            title: title,
            chip: ModelBadge.chip(selection: model, effort: nil, catalog: source.models),
            place: ModelRoute.place(server: source.title, door: door), rungs: rungs,
            rung: rung?.id, slot: slot,
            spoken: Localized.text("Now: %@ on %@", title, source.title))
    }

    /// The level a press on a card's meter asks for next: the model's own levels coldest to
    /// hottest, then the server's own choice, then round to the coldest again. A card that keeps
    /// the level it is taken at starts the walk from the coldest.
    public static func nextLevel(after current: PresetEffort, options: [String]) -> PresetEffort? {
        let levels = ModelDial.ascending(options: options)
            .filter { !EffortVocabulary.isAutomatic($0) }
        guard !levels.isEmpty else { return nil }
        let ring: [PresetEffort] = levels.map { .level($0) } + [.server]
        let here: Int?
        switch current {
        case .keep: here = nil
        case .server: here = ring.count - 1
        case .level(let level):
            here = levels.firstIndex { EffortVocabulary.same($0, level) }
        }
        return ring[((here ?? -1) + 1) % ring.count]
    }

    /// The levels a card's own menu offers, each as the pair it would make the slot: the model's
    /// own, coldest first, then the server's choice, then keeping whatever the chat holds.
    public static func levelChoices(
        for card: PartyCard, sources: [ModelSource], agentOptions: [String]
    ) -> [(title: String, effort: PresetEffort, isOn: Bool)] {
        guard let resolved = card.resolved, card.takesLevels,
            let source = sources.first(where: { $0.profileID == card.profileID })
        else { return [] }
        let options = ModelEffort.ladder(
            models: source.models, selection: resolved.selection, agent: source.backend,
            agentOptions: agentOptions)
        var choices: [(title: String, effort: PresetEffort, isOn: Bool)] = ModelDial.ascending(
            options: options
        )
        .filter { !EffortVocabulary.isAutomatic($0) }
        .map { level in
            let isOn: Bool
            if case .level(let held) = resolved.effort {
                isOn = EffortVocabulary.same(held, level)
            } else {
                isOn = false
            }
            return (
                ModelDial.isPower(level) ? Ultracode.menuTitle.lowercased() : level, .level(level),
                isOn
            )
        }
        choices.append((Localized.text("Server decides"), .server, resolved.effort == .server))
        choices.append((Localized.text("Keep the chat's level"), .keep, resolved.effort == .keep))
        return choices
    }
}
