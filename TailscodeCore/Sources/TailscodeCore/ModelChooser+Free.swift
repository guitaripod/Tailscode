import CodingAgentKit
import Foundation

/// What a person can run without paying, gathered from everything their servers list: a section
/// near the head of the list that shows its best few until it is opened, the answer to a search
/// for "free", and one of the week's boards, where the ones no server of theirs runs yet are too.
extension ModelChooser {
    /// The section of the models that cost nothing right now.
    public static let freeID = "·free"
    /// How many the section shows before it is opened.
    static let freeShown = 3

    /// The models of a list that are free right now, best first, each with only its free ways in,
    /// so a pick from here never goes through a door that bills.
    func freeModels(in candidates: [ModelCandidate]) -> [ModelCandidate] {
        guard !intelReading.free.isEmpty else { return [] }
        return candidates
            .compactMap { candidate -> (candidate: ModelCandidate, standing: ModelStanding)? in
                let offers = candidate.offers.filter { intelReading.free[$0.selection.rawValue] != nil }
                guard !offers.isEmpty else { return nil }
                let free = candidate.offering(offers)
                return (free, ModelStanding(intelReading.facts(of: free)))
            }
            .sorted { lhs, rhs in
                if lhs.standing != rhs.standing { return lhs.standing > rhs.standing }
                return lhs.candidate.name.localizedCaseInsensitiveCompare(rhs.candidate.name) == .orderedAscending
            }
            .map(\.candidate)
    }

    /// The free models as a section: whole for a search that asked for them, else its best few
    /// under a heading that opens onto the rest. A provider nobody has used lately is no reason to
    /// leave one out, because what a person has not tried is what this is for.
    func freeSection(in candidates: [ModelCandidate], whole: Bool = false) -> [ModelChooserSection] {
        let free = freeModels(in: candidates)
        guard !free.isEmpty else { return [] }
        let folds = !whole && free.count > Self.freeShown
        let shut = folds && collapsed.contains(Self.freeID)
        return [
            ModelChooserSection(
                id: Self.freeID, title: Localized.text("Free now"),
                detail: shut
                    ? Localized.text("Best %@ of %@", "\(Self.freeShown)", "\(free.count)")
                    : Self.modelCount(free.count) + " · " + Localized.text("Best first"),
                rows: free.prefix(shut ? Self.freeShown : free.count).flatMap { freeRows(for: $0, section: Self.freeID) },
                canCollapse: folds, isCollapsed: shut, count: free.count)
        ]
    }

    /// A free model's rows, its second line saying how good it is, what it holds and who gives it away.
    func freeRows(for candidate: ModelCandidate, section: String, namesMachine: Bool = false) -> [ModelChooserRow] {
        rows(for: candidate, section: section, highlight: [], namesMachine: namesMachine).map { row in
            row.isNested ? row : row.saying(FreeModel.plain(row.title), freeWords(for: candidate))
        }
    }

    private func freeWords(for candidate: ModelCandidate) -> String {
        let gifts = candidate.offers.compactMap { intelReading.free[$0.selection.rawValue] }
        var parts = [ModelIntelWords.scores(intelReading.facts(of: candidate), ranked: intelReading.ranksAreCurrent)]
        if let context = candidate.primary.model.contextWindow ?? gifts.first?.contextLength {
            parts.append(ModelIntelWords.context(context))
        }
        var services: [String] = []
        for gift in gifts where !services.contains(gift.service.title) { services.append(gift.service.title) }
        parts.append(services.joined(separator: ", "))
        let text = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Whether a word of a query asks for what costs nothing, in English or the person's language.
    static func asksForFree(_ word: String) -> Bool {
        word == "free" || ["Free now", "no cost"].contains { word == Localized.text($0).lowercased() }
    }

    /// Whether the whole query is that one word, which is answered with the free list itself.
    var asksOnlyForFree: Bool {
        !query.isEmpty && Self.asksForFree(query.lowercased()) && !intelReading.free.isEmpty
    }

    /// Puts the cursor on a free route in the section that lists it, opened.
    mutating func revealFree(_ route: ModelRoute) -> Bool {
        guard intelReading.free[route.selection.rawValue] != nil else { return false }
        setCollapsed(false, section: Self.freeID)
        guard let at = rows.firstIndex(where: { $0.sectionID == Self.freeID && $0.selection == route.selection })
        else { return false }
        focus(at)
        return true
    }
}

extension ModelChooserRow {
    /// The same row in other words.
    func saying(_ title: String, _ detail: String) -> ModelChooserRow {
        ModelChooserRow(
            kind: kind, profileID: profileID, serverName: serverName, isElsewhere: isElsewhere,
            sectionID: sectionID, title: title, detail: detail, highlight: highlight, facts: facts,
            isSelected: isSelected, isExpanded: isExpanded, canExpand: canExpand, isNested: isNested,
            wall: wall, isPinned: isPinned)
    }
}

extension ModelIntelWords {
    /// How a model scores, in the order that matters to an agent's work. One nobody has scored says
    /// so, and how much it is used where that is known.
    static func scores(_ intel: ModelIntel?, ranked: Bool) -> String {
        var parts: [String] = []
        if let score = intel?.codingAgent { parts.append(Localized.text("coding %@", "\(score)")) }
        if let score = intel?.intelligence { parts.append(Localized.text("index %@", "\(score)")) }
        if parts.isEmpty {
            parts.append(Localized.text("not scored yet"))
            if ranked, let rank = intel?.rank { parts.append(Localized.text("#%@ by tokens", "\(rank)")) }
        }
        return parts.joined(separator: " · ")
    }

    static func context(_ tokens: Int) -> String {
        Localized.text("%@ context", StatusFacts.tokens(tokens))
    }
}

extension ModelIntelBoard {
    /// Everything given away right now, best first: what a server of the person's runs, then what
    /// none of them does yet and what it would take.
    static func free(
        book: ModelIntelBook?, candidates: [ModelCandidate], sources: [ModelSource], used: Set<String>, now: Date
    ) -> ModelIntelBoard {
        let gifts = book?.freeModels(now: now) ?? []
        guard let book, !gifts.isEmpty else {
            return ModelIntelBoard(
                order: .free, reachable: [], elsewhere: [],
                caption: Localized.text("The lists of free models have not been read yet"))
        }
        var reach: [String: (offer: ModelOffer, candidate: ModelCandidate, gift: FreeModel)] = [:]
        for candidate in candidates {
            for offer in candidate.offers {
                guard let gift = book.freeModel(for: offer, now: now) else { continue }
                if let held = reach[gift.key], !held.candidate.isElsewhere || candidate.isElsewhere { continue }
                reach[gift.key] = (offer, candidate, gift)
            }
        }
        var reachable: [Entry] = []
        var elsewhere: [Entry] = []
        for gift in gifts {
            let intel = book.entries[gift.key]
            let figure = ModelStanding(intel).score.map { "\($0)" } ?? "—"
            var parts = [ModelIntelWords.scores(intel, ranked: book.ranksAreCurrent(now: now))]
            if let held = reach[gift.key] {
                let source = sources.first { $0.profileID == held.candidate.profileID }
                let route = source.map { ModelRoutes.route(held.offer.selection, on: $0, use: ModelRouteUse()) }
                if used.contains(held.offer.selection.rawValue) { parts.append(Localized.text("yours")) }
                parts.append(place(route?.place ?? held.candidate.serverName, through: held.gift.service))
                reachable.append(
                    Entry(
                        key: gift.key, title: FreeModel.plain(held.candidate.name), figure: figure, figureTone: .plain,
                        detail: joined(parts), relation: .reachable, route: route,
                        mark: MarkLook.maker(id: gift.id, name: gift.name)))
            } else {
                switch gift.service {
                case .zen: parts.append(Localized.text("opencode runs it, no key needed"))
                case .openRouter: parts.append(Localized.text("needs an OpenRouter key"))
                }
                elsewhere.append(
                    Entry(
                        key: gift.key, title: gift.name, figure: figure, figureTone: .plain,
                        detail: joined(parts), relation: .elsewhere, route: nil,
                        mark: MarkLook.maker(id: gift.id, name: gift.name)))
            }
        }
        return ModelIntelBoard(
            order: .free, reachable: reachable, elsewhere: elsewhere,
            caption: Localized.text(
                "Free at OpenRouter and OpenCode Zen right now. An offer has a limit, can end any day, and whoever runs it may keep what you send. Scores: Artificial Analysis."))
    }

    /// Where a free model runs and who gives it away, who is named once when the provider is them.
    private static func place(_ place: String, through service: FreeModel.Service) -> String {
        let steps = place.components(separatedBy: "·").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = steps.last, service.title.hasPrefix(last) else { return joined([place, service.title]) }
        return joined(steps.dropLast() + [service.title])
    }

    private static func joined(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
