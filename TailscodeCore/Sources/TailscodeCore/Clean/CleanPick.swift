import Foundation

/// How a stop that rewrites keeps a reply without a model: it chooses whole sentences and never
/// clips one. Every sentence is weighed by where it stands (agents lead with the outcome), by what
/// it is (a paragraph's or a top-level item's first sentence names its point, a nested item
/// rarely does), by whether it is the reason after a bare verdict ("I'd say no."), and by how much
/// it shares with the questions the reply ends on, so the sentence a question leans on stays
/// beside it. The best set that fits the stop's words and sentences is kept in the reply's own
/// order. A sentence holding what the person keeps stays in its place, unless it is so long that it
/// would undo the stop, when `CleanCheck.restoring` brings back only its clauses with the numbers; a link or a file whose
/// sentence did not make the cut rides alone on one line after the words, never the whole
/// sentence again.
enum CleanPick {
    struct Unit: Equatable {
        let block: Int
        let order: Int
        let text: String
        let words: Int
        var score: Double
        var must: Bool
        /// Holds only a link or a file the person keeps, which can ride alone if the sentence goes.
        var compact: Bool
    }

    /// A lead this short is a verdict, and the sentence after it is its reason.
    static let verdictWords = 6
    /// The most sentences beyond the lead a stop chooses from, best first.
    static let candidates = 24

    /// The sentences of a stop's choosing, grouped back into the reply's blocks.
    static func shortened(
        _ prose: [CleanBlock], lead: Int, level: CleanLevel, ceiling: Int, keeps: Set<CleanKeep>, focus: [String]
    ) -> [CleanBlock] {
        var units = Self.units(prose, lead: lead, level: level, keeps: keeps, focus: focus)
        guard let leadUnit = units.firstIndex(where: { $0.block == lead }) else { return [] }
        let leadWords = units[leadUnit].words
        let limit = Self.leadLimit(level, ceiling: ceiling)
        if leadWords > limit, !(keeps.contains(.errors) && CleanFacts.isAboutErrors(units[leadUnit].text)) {
            let text = Self.unlabelled(units[leadUnit].text, level: level)
            units[leadUnit] = Unit(
                block: lead, order: units[leadUnit].order, text: CleanText.clause(text, words: limit),
                words: min(leadWords, limit), score: units[leadUnit].score, must: true, compact: false)
        }
        var chosen = Self.choose(units, level: level, ceiling: ceiling, verdict: leadWords <= verdictWords)
        var blocks = Self.write(units.filter { chosen.contains($0.order) }, prose: prose, level: level)
        let removable = units.filter { chosen.contains($0.order) && !$0.must }.sorted { $0.score < $1.score }
        for unit in removable {
            guard CleanText.proseWords(blocks) > ceiling else { break }
            chosen.remove(unit.order)
            blocks = Self.write(units.filter { chosen.contains($0.order) }, prose: prose, level: level)
        }
        let said = CleanText.markdown(blocks)
        if let line = Self.factLine(units.filter { $0.compact && !chosen.contains($0.order) }, said: said, keeps: keeps) {
            blocks.append(line)
        }
        return blocks
    }

    /// The longest lead kept whole: past it the lead is cut at a clause.
    private static func leadLimit(_ level: CleanLevel, ceiling: Int) -> Int {
        switch level {
        case .grunt: ceiling
        case .telegram: ceiling * 2
        default: ceiling * 3 / 2
        }
    }

    /// The most sentences a stop keeps beyond its lead and what the person keeps.
    private static func extra(_ level: CleanLevel, verdict: Bool) -> Int {
        switch level {
        case .grunt: verdict ? 1 : 0
        case .telegram: verdict ? 2 : 1
        default: 7
        }
    }

    static func units(
        _ prose: [CleanBlock], lead: Int, level: CleanLevel, keeps: Set<CleanKeep>, focus: [String]
    ) -> [Unit] {
        let asked = focus.reduce(into: Set<String>()) { $0.formUnion(terms($1)) }
        let sentenceKeeps = keeps.subtracting([.code])
        let whole = CleanCheck.wholeSentence(level)
        var units: [Unit] = []
        var order = 0
        var leadIsVerdict = false
        for (index, block) in prose.enumerated() where !block.isHeading {
            for (position, sentence) in CleanText.sentences(block.body).enumerated() {
                let words = CleanText.words(sentence)
                let isLead = index == lead && position == 0
                guard words > 0, isLead || !Self.introduces(sentence) else { continue }
                var score = 1 / (1 + 0.15 * Double(order))
                switch block.kind {
                case .item(let depth, _):
                    if depth > 0 {
                        score -= 0.4
                    } else if position == 0 {
                        score += level == .briefing ? 0.8 : 0.2
                    }
                default:
                    if position == 0 { score += level == .briefing ? 0.5 : 0.2 }
                }
                if index == lead, position == 0 { leadIsVerdict = words <= verdictWords }
                if index == lead, position == 1 { score += leadIsVerdict ? 1.0 : (level == .briefing ? 0.6 : 0) }
                if !asked.isEmpty {
                    let shared = terms(sentence).intersection(asked).count
                    score += 3 * Double(shared) / Double(max(4, asked.count))
                }
                let holds = !sentenceKeeps.isEmpty && CleanCheck.isKept(sentence, keeps: sentenceKeeps)
                let facts = holds ? CleanFacts(sentence) : nil
                let carries =
                    holds
                    && ((sentenceKeeps.contains(.numbers) && !(facts?.numbers.isEmpty ?? true) && words <= whole)
                        || (sentenceKeeps.contains(.errors) && CleanFacts.isAboutErrors(sentence)))
                units.append(
                    Unit(
                        block: index, order: order, text: sentence, words: words, score: score,
                        must: isLead || carries, compact: holds && !carries && !isLead))
                order += 1
            }
        }
        return units
    }

    /// The orders of the sentences kept: every one that must stay, then the best of the rest that
    /// fit the stop's words and sentence count, found exactly over the strongest candidates.
    static func choose(_ units: [Unit], level: CleanLevel, ceiling: Int, verdict: Bool) -> Set<Int> {
        let must = units.filter(\.must)
        var chosen = Set(must.map(\.order))
        let room = ceiling - must.reduce(0) { $0 + $1.words }
        let count = extra(level, verdict: verdict)
        guard room > 0, count > 0 else { return chosen }
        let pool = units.filter { !$0.must && $0.words <= room }.sorted { $0.score > $1.score }.prefix(candidates)
        guard !pool.isEmpty else { return chosen }
        let items = Array(pool)
        let width = room + 1
        var scores = [Double](repeating: -1, count: (count + 1) * width)
        var masks = [UInt32](repeating: 0, count: (count + 1) * width)
        scores[0] = 0
        var reached = 0
        for (index, item) in items.enumerated() {
            let bit = UInt32(1) << UInt32(index)
            for taken in stride(from: min(count, index + 1), through: 1, by: -1) {
                let row = taken * width
                let below = row - width
                var words = min(room, reached + item.words)
                while words >= item.words {
                    let from = scores[below + words - item.words]
                    if from >= 0, from + item.score > scores[row + words] {
                        scores[row + words] = from + item.score
                        masks[row + words] = masks[below + words - item.words] | bit
                    }
                    words -= 1
                }
            }
            reached = min(room, reached + item.words)
        }
        var top = (score: 0.0, mask: UInt32(0))
        for cell in scores.indices where scores[cell] > top.score { top = (scores[cell], masks[cell]) }
        for (index, item) in items.enumerated() where top.mask & (1 << UInt32(index)) != 0 {
            chosen.insert(item.order)
        }
        return chosen
    }

    /// A sentence that only sets up what follows it ("**Show page, three columns:**"), which says
    /// nothing once what it introduces is gone.
    static func introduces(_ sentence: String) -> Bool {
        sentence.reversed().first { !$0.isWhitespace && $0 != "*" && $0 != "_" } == ":"
    }

    /// The kept sentences as blocks: Briefing keeps the reply's shape, its headings and items;
    /// Telegram and Grunt read as one paragraph.
    private static func write(_ kept: [Unit], prose: [CleanBlock], level: CleanLevel) -> [CleanBlock] {
        let sorted = kept.sorted { $0.order < $1.order }
        guard level == .briefing else {
            let line = sorted.map { Self.unlabelled($0.text, level: level) }.joined(separator: " ")
            return line.isEmpty ? [] : [CleanBlock(kind: .paragraph, body: line)]
        }
        var out: [CleanBlock] = []
        for (index, block) in prose.enumerated() {
            if block.isHeading {
                out.append(block)
                continue
            }
            let mine = sorted.filter { $0.block == index }
            guard !mine.isEmpty else { continue }
            var shortened = block
            shortened.body = mine.map(\.text).joined(separator: " ")
            out.append(shortened)
        }
        return CleanDecisions.droppingEmptySections(out)
    }

    /// A sentence standing alone in a paragraph, without the bold label its list item gave it.
    private static func unlabelled(_ sentence: String, level: CleanLevel) -> String {
        level == .briefing ? sentence : CleanRules.unlabelled(sentence)
    }

    /// The links and files the person keeps that left with their sentences, on one line.
    static func factLine(_ left: [Unit], said: String, keeps: Set<CleanKeep>) -> CleanBlock? {
        let have = CleanFacts(said)
        var items: [String] = []
        for unit in left {
            items += facts(of: unit.text, have: have, keeps: keeps).filter { !items.contains($0) }
        }
        guard !items.isEmpty else { return nil }
        return CleanBlock(kind: .paragraph, body: items.joined(separator: " · "))
    }

    /// The links (as the reply wrote them, label and all) and files of a sentence the words said
    /// so far lack.
    static func facts(of sentence: String, have: CleanFacts, keeps: Set<CleanKeep>) -> [String] {
        let facts = CleanFacts(sentence)
        var out: [String] = []
        if keeps.contains(.links), sentence.contains("://") {
            let range = NSRange(sentence.startIndex..., in: sentence)
            var linked: Set<String> = []
            for match in markdownLink.matches(in: sentence, range: range) {
                guard let whole = Range(match.range, in: sentence), let url = Range(match.range(at: 1), in: sentence)
                else { continue }
                let address = String(sentence[url])
                linked.insert(address)
                if !have.links.contains(address) { out.append(String(sentence[whole])) }
            }
            for link in facts.links.sorted() where !have.links.contains(link) && !linked.contains(where: { $0.hasPrefix(link) }) {
                out.append(link)
            }
        }
        if keeps.contains(.files) {
            let known = have.files.union(have.code)
            for file in facts.files.sorted() where !known.contains(file) { out.append("`\(file)`") }
        }
        return out
    }

    private static let address = try! NSRegularExpression(pattern: #"https?://[^\s)\]>]+"#)

    private static let markdownLink = try! NSRegularExpression(pattern: #"\[[^\]\n]+\]\((https?://[^)\s]+)\)"#)

    /// Words too common to tie a sentence to a question.
    private static let common: Set<String> = [
        "the", "and", "for", "you", "your", "that", "this", "with", "from", "are", "was", "were", "but", "not", "can",
        "could", "should", "would", "will", "shall", "have", "has", "had", "its", "it's", "into", "onto", "than",
        "then", "them", "they", "their", "there", "what", "which", "when", "where", "who", "why", "how", "all",
        "any", "one", "own", "out", "also", "just", "now", "yes", "don't", "i'd", "i'll", "i'm", "let", "want",
        "like", "make", "made", "does", "did", "being", "been", "our", "his", "her", "she", "him", "more", "most",
        "some", "such", "only", "very", "each", "both", "about", "over", "under", "after", "before", "keep", "build",
        "those", "these", "other", "every", "without", "within", "here", "still", "even", "much", "many", "same",
    ]

    /// The words of a sentence that say what it is about.
    static func terms(_ text: String) -> Set<String> {
        subjects.value(of: text, readTerms)
    }

    private static let subjects = CleanMemo<Set<String>>()

    private static func readTerms(_ text: String) -> Set<String> {
        let plain = CleanText.plain(text)
        let unlinked =
            plain.contains("://")
            ? address.stringByReplacingMatches(in: plain, range: NSRange(plain.startIndex..., in: plain), withTemplate: " ")
            : plain
        return Set(
            unlinked.lowercased()
                .split { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "'" }
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-'")) }
                .filter { $0.count > 2 && !common.contains($0) })
    }

    /// How alike two questions are by what they are about: the share of their subject words in
    /// common.
    static func likeness(_ one: String, _ other: String) -> Double {
        let a = terms(one)
        let b = terms(other)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(a.union(b).count)
    }
}
