import CodingAgentKit
import Foundation

extension ModelChooser {
    /// The given candidates ordered by how well each name answers the query. Ties inside a tier
    /// break on what the person picked recently, then alphabetically, so the list never reshuffles
    /// itself for reasons nobody can see. `asking` reads another query over the same catalog, for a
    /// surface that searches every machine at once without moving this list.
    func matches(
        in candidates: [ModelCandidate], asking: String? = nil
    ) -> [(ModelCandidate, [Int])] {
        let query = asking ?? self.query
        let recency = Dictionary(
            uniqueKeysWithValues: recents.enumerated().map { ($0.element, $0.offset) })
        func rank(_ candidate: ModelCandidate) -> Int {
            candidate.offers.compactMap { recency[$0.selection] }.min() ?? Int.max
        }
        guard !query.isEmpty else {
            return
                candidates
                .map { (candidate: $0, walled: walls[$0.selection.rawValue] != nil, name: alphabetical($0)) }
                .sorted { lhs, rhs in
                    if lhs.walled != rhs.walled { return !lhs.walled }
                    return lhs.name < rhs.name
                }
                .map { ($0.candidate, []) }
        }
        let words = Self.words(of: query)
        if let free = freeMatches(in: candidates, words: words) { return free }
        return matches(in: candidates, words: words, rank: rank)
    }

    /// A query with "free" in it is asked of the free models alone, each with only its free ways
    /// in: on its own it is the list of them, best first, and beside a name it picks the free way
    /// into that model. Nil where nothing free answers, and the query means what any other does.
    private func freeMatches(in candidates: [ModelCandidate], words: [String]) -> [(ModelCandidate, [Int])]? {
        guard words.contains(where: Self.asksForFree) else { return nil }
        let free = freeModels(in: candidates)
        let rest = words.filter { !Self.asksForFree($0) }
        let found = rest.isEmpty
            ? free.map { ($0, []) }
            : free.compactMap { candidate -> (ModelCandidate, [Int])? in
                guard let hit = Self.classify(candidate, words: rest), hit.missed == 0, !hit.guessed else { return nil }
                return (candidate, hit.highlight)
            }
        return found.isEmpty ? nil : found
    }

    private func matches(
        in candidates: [ModelCandidate], words: [String], rank: (ModelCandidate) -> Int
    ) -> [(ModelCandidate, [Int])] {
        let scored =
            candidates
            .compactMap { candidate -> (ModelCandidate, ModelMatch, Int, [Int], Bool)? in
                guard let found = Self.classify(candidate, words: words) else { return nil }
                return (candidate, found.kind, found.missed, found.highlight, found.guessed)
            }
        let answered = scored.filter { $0.2 == 0 }
        let meant = answered.filter { !$0.4 }
        let listed = answered.isEmpty ? scored : meant.isEmpty ? answered : meant
        return
            listed
            .map { found in
                let candidate = found.0
                return (
                    found: found, walled: walls[candidate.selection.rawValue] != nil,
                    retired: retired.contains(candidate.id), recent: rank(candidate),
                    name: alphabetical(candidate))
            }
            .sorted { lhs, rhs in
                if lhs.found.2 != rhs.found.2 { return lhs.found.2 < rhs.found.2 }
                if lhs.found.1 != rhs.found.1 { return lhs.found.1 < rhs.found.1 }
                if lhs.found.0.isElsewhere != rhs.found.0.isElsewhere { return !lhs.found.0.isElsewhere }
                if lhs.walled != rhs.walled { return !lhs.walled }
                if lhs.retired != rhs.retired { return !lhs.retired }
                if lhs.recent != rhs.recent { return lhs.recent < rhs.recent }
                return lhs.name < rhs.name
            }
            .map { (routed($0.found.0, for: words), $0.found.3) }
    }

    /// Where a candidate's name falls in the catalog's alphabetical order, read from the order
    /// settled once when the chooser was made: a locale-aware comparison inside every sort was
    /// most of what a keystroke cost on a catalog of hundreds.
    private func alphabetical(_ candidate: ModelCandidate) -> Int {
        alphabet[candidate.name] ?? Int.max
    }

    /// Ranks every name by `localizedCaseInsensitiveCompare`, names it calls the same sharing a
    /// rank, so comparing two ranks answers exactly what comparing the two names did.
    static func alphabet(of all: [String]) -> [String: Int] {
        let names = Array(Set(all))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        var ranks: [String: Int] = [:]
        var rank = 0
        for (index, name) in names.enumerated() {
            if index > 0, names[index - 1].localizedCaseInsensitiveCompare(name) != .orderedSame { rank += 1 }
            ranks[name] = rank
        }
        return ranks
    }

    /// A folded row as a search offers it. The door the query named goes first: "opus openrouter"
    /// is a person saying which door as well as which model, and a row that answered with another
    /// door would send the pick through a bill they did not ask for. With no door named, the row
    /// picks through a provider in use, while the search itself still finds what none of them run.
    private func routed(_ candidate: ModelCandidate, for words: [String]) -> ModelCandidate {
        guard let named = Self.door(named: words, in: candidate) else {
            return offered([candidate]).first ?? candidate
        }
        guard named > 0 else { return candidate }
        var offers = candidate.offers
        offers.insert(offers.remove(at: named), at: 0)
        return candidate.offering(offers)
    }

    /// Which of a candidate's offers the query names the door of. A word the model's own name
    /// carries names no door: "deepseek" is the model, whoever serves it.
    private static func door(named words: [String], in candidate: ModelCandidate) -> Int? {
        let name = candidate.name.lowercased()
        let asked = words.filter { $0.count > 1 && !name.contains($0) }
        guard !asked.isEmpty else { return nil }
        return candidate.offers.firstIndex { offer in
            let door = ModelNeedles.tokens(offer.gate?.id ?? offer.providerID)
                + ModelNeedles.tokens(offer.doorName)
            return asked.contains { word in door.contains { $0.hasPrefix(word) } }
        }
    }

    /// What a query is made of: a person searching for a model types its descriptor as readily as
    /// its codename — "inkling 2 mini nvfp4" — and most of those words (the size, the quant, the
    /// engine) are nowhere in the catalog, which carries ids and names alone. So a multi-word query
    /// is matched word by word while some row answers every word — the answer that contains the
    /// query is the answer it was asking for — and only when nothing does does the list fall back
    /// to the rows that answer most of it, so a word nobody's catalog carries (the quant, the
    /// engine) never throws away the row the person was sure about.
    private static func words(of query: String) -> [String] {
        query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// `guessed` is a row some word of the query reached only as scattered letters. Such a row is
    /// an answer to a typo and to nothing else, so it is listed only while no row answers every
    /// word outright: "grok" must not bring "GPT-3.5 Turbo 16k" for the g, r, o and k in it.
    private struct Found {
        let kind: ModelMatch
        let missed: Int
        let highlight: [Int]
        let guessed: Bool
    }

    private static func classify(_ candidate: ModelCandidate, words: [String]) -> Found? {
        guard words.count > 1 else {
            guard let word = words.first, let hit = classify(candidate, needle: word) else {
                return nil
            }
            return Found(kind: hit.0, missed: 0, highlight: hit.1, guessed: hit.0 == .scattered)
        }
        var best: (ModelMatch, [Int])?
        var missed = 0
        var guessed = false
        for word in words {
            guard let hit = classify(candidate, needle: word) else {
                missed += 1
                continue
            }
            if hit.0 == .scattered { guessed = true }
            if best == nil || hit.0 < best!.0 { best = hit }
        }
        guard let best, missed < words.count else { return nil }
        return Found(kind: best.0, missed: missed, highlight: best.1, guessed: guessed)
    }

    /// Tried best-first over the name, then over everything else the person might have typed —
    /// a provider, a family, the raw id — so "ollama", "claude" and "sonnet-4-5" all find rows,
    /// but a name that answers the query outranks a provider that merely carries it. Letters
    /// scattered through the name are tried last: a word that is a door's is that door, whatever
    /// letters the name happens to hold.
    private static func classify(
        _ candidate: ModelCandidate, needle: String
    ) -> (ModelMatch, [Int])? {
        let name = Array(candidate.name.lowercased())
        let letters = Array(needle)
        if name == letters { return (.exact, Array(0..<name.count)) }
        if let start = run(of: letters, in: name) {
            if start == 0 { return (.prefix, Array(start..<(start + letters.count))) }
            let boundary = !name[start - 1].isLetter && !name[start - 1].isNumber
            return (boundary ? .word : .inner, Array(start..<(start + letters.count)))
        }
        let elsewhere =
            candidate.offers.contains {
                $0.providerName.lowercased().contains(needle)
                    || $0.providerID.lowercased().contains(needle)
                    || $0.gate?.id.lowercased().contains(needle) == true
                    || $0.gate?.title.lowercased().contains(needle) == true
                    || $0.model.id.lowercased().contains(needle)
            } || candidate.family.title.lowercased().contains(needle)
            || candidate.serverName.lowercased().contains(needle)
        if elsewhere { return (.elsewhere, []) }
        return subsequence(of: letters, in: name).map { (.scattered, $0) }
    }

    private static func run(of letters: [Character], in name: [Character]) -> Int? {
        guard !letters.isEmpty, letters.count <= name.count else { return nil }
        for start in 0...(name.count - letters.count)
        where Array(name[start..<(start + letters.count)]) == letters {
            return start
        }
        return nil
    }

    private static func subsequence(of letters: [Character], in name: [Character]) -> [Int]? {
        var hits: [Int] = []
        var index = 0
        for letter in letters {
            guard let found = name[index...].firstIndex(of: letter) else { return nil }
            hits.append(found)
            index = found + 1
        }
        return hits
    }
}
