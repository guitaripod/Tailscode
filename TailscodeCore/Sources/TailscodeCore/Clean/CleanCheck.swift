import Foundation

/// A model's tidying is checked, never trusted. Dropped sentences that carry a fact or ask
/// something stay; rewritten words that name a number, a file, a link or a code span the reply
/// never did are thrown away whole; and whatever the person asked to keep that the rewrite lost
/// comes back word for word.
public enum CleanCheck {
    /// The blocks with the model's dropped sentences out, protected sentences kept whatever it said.
    public static func applying(drop: Set<String>, to blocks: [CleanBlock], keeps: Set<CleanKeep>) -> [CleanBlock] {
        guard !drop.isEmpty else { return blocks }
        var out: [CleanBlock] = []
        for block in blocks {
            guard !block.isVerbatim, !block.isHeading, block.kind != .rule else {
                out.append(block)
                continue
            }
            let sentences = CleanText.sentences(block.body)
            let kept = sentences.filter { sentence in
                !drop.contains(sentence) || CleanAsk.isProtected(sentence) || Self.isKept(sentence, keeps: keeps)
            }
            guard !kept.isEmpty else { continue }
            var edited = block
            if kept.count != sentences.count { edited.body = kept.joined(separator: " ") }
            out.append(edited)
        }
        return CleanDecisions.droppingEmptySections(out)
    }

    static func isKept(_ sentence: String, keeps: Set<CleanKeep>) -> Bool {
        if keeps.contains(.errors), CleanFacts.isAboutErrors(sentence) { return true }
        guard !keeps.isDisjoint(with: [.numbers, .files, .links]) else { return false }
        return CleanFacts(sentence).holds(keeps)
    }

    public enum Verdict: Sendable, Equatable {
        case accepted([CleanBlock])
        /// Why the words were thrown away, for a bench to count.
        case rejected(String)
    }

    /// A rewrite read into blocks, held to the reply it came from. `source` is the reply's prose,
    /// questions out.
    public static func rewrite(_ text: String, source: [CleanBlock], level: CleanLevel, keeps: Set<CleanKeep>) -> Verdict {
        var blocks = CleanText.blocks(Self.unwrapped(text)).filter { block in
            switch block.kind {
            case .heading, .code, .table, .rule: false
            default: true
            }
        }
        blocks = blocks.compactMap { block in
            let sentences = CleanText.sentences(block.body).filter {
                !CleanText.plain($0).trimmingCharacters(in: .whitespaces).hasSuffix("?")
            }
            guard !sentences.isEmpty else { return nil }
            var kept = block
            kept.body = sentences.joined(separator: " ")
            return kept
        }
        guard !blocks.isEmpty else { return .rejected("empty") }
        let written = CleanText.proseWords(blocks)
        let sourceText = CleanText.markdown(source.filter { !$0.isVerbatim })
        let sourceWords = CleanText.words(sourceText)
        if let ceiling = level.wordCeiling, written > Int(Double(ceiling) * 1.6) { return .rejected("long") }
        if written >= sourceWords { return .rejected("not shorter") }
        let facts = CleanFacts(CleanText.markdown(blocks))
        if !facts.isCovered(by: CleanFacts(sourceText)) { return .rejected("invented") }
        return .accepted(Self.restoring(keeps: keeps, into: blocks, from: source, level: level))
    }

    /// What the person keeps that the shorter words lost, put back after them: a question or a
    /// sentence whose number or error the words never said comes back whole as an item; a link or
    /// a file whose sentence the words already tell comes back alone, on one line, so a reply is
    /// never said twice. A keep is a promise, and so is a question, which is kept whatever the
    /// person ticked. A sentence longer than `wholeSentence` brings back only its clauses with the
    /// lost numbers, and its links and files alone, so one digit never holds a stop to every word.
    public static func restoring(
        keeps: Set<CleanKeep>, into blocks: [CleanBlock], from source: [CleanBlock], level: CleanLevel
    ) -> [CleanBlock] {
        let whole = Self.wholeSentence(level)
        let sentenceKeeps = keeps.subtracting([.code])
        let written = CleanText.markdown(blocks)
        let plainWritten = CleanText.plain(written)
        let have = CleanFacts(written)
        let told = CleanPick.terms(written)
        var missing: [String] = []
        var facts: [String] = []
        for block in source where !block.isVerbatim {
            for sentence in CleanText.sentences(block.body) {
                if Self.isQuestion(sentence) {
                    if !plainWritten.contains(CleanText.plain(sentence).prefix(24)), !missing.contains(sentence) {
                        missing.append(sentence)
                    }
                    continue
                }
                guard Self.isKept(sentence, keeps: sentenceKeeps) else { continue }
                let found = CleanFacts(sentence)
                let terms = CleanPick.terms(sentence)
                let said = !terms.isEmpty && Double(terms.intersection(told).count) / Double(terms.count) >= Self.told
                let lostNumbers = sentenceKeeps.contains(.numbers) && !found.numbers.isSubset(of: have.numbers)
                let lostError =
                    sentenceKeeps.contains(.errors) && CleanFacts.isAboutErrors(sentence) && !said
                    && !plainWritten.contains(CleanText.plain(sentence).prefix(24))
                let isLong = CleanText.words(sentence) > whole
                if isLong, !lostError {
                    var known = have
                    if lostNumbers {
                        let part = CleanText.clauses(
                            of: sentence, holding: found.numbers.subtracting(have.numbers))
                        if !missing.contains(part) { missing.append(part) }
                        known = CleanFacts(written + "\n" + part)
                    }
                    for fact in CleanPick.facts(of: sentence, have: known, keeps: sentenceKeeps) where !facts.contains(fact) {
                        facts.append(fact)
                    }
                    continue
                }
                if lostNumbers || lostError {
                    if !missing.contains(sentence) { missing.append(sentence) }
                    continue
                }
                let lost = CleanPick.facts(of: sentence, have: have, keeps: sentenceKeeps)
                guard !lost.isEmpty else { continue }
                if !said {
                    if !missing.contains(sentence) { missing.append(sentence) }
                    continue
                }
                for fact in lost where !facts.contains(fact) { facts.append(fact) }
            }
        }
        var out = blocks + missing.map { CleanBlock(kind: .item(depth: 0, marker: "-"), body: $0) }
        if !facts.isEmpty { out.append(CleanBlock(kind: .paragraph, body: facts.joined(separator: " · "))) }
        return out
    }

    /// The longest sentence, in words, that a number the person keeps holds whole at a stop.
    static func wholeSentence(_ level: CleanLevel) -> Int {
        level.wordCeiling.map { max(12, $0 / 2) } ?? .max
    }

    /// The share of a sentence's subject words a rewrite must use for the sentence to count as
    /// told: a summary paraphrases, so it rarely reuses more than half.
    static let told = 0.4

    /// Whether a sentence asks the reader something.
    static func isQuestion(_ sentence: String) -> Bool {
        guard sentence.utf8.contains(UInt8(ascii: "?")) else { return false }
        return CleanText.plain(sentence).trimmingCharacters(in: .whitespaces).hasSuffix("?")
    }

    /// The model's words without a label or quotes around them.
    static func unwrapped(_ text: String) -> String {
        var out = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for label in ["TL;DR:", "TLDR:", "Summary:", "In short:", "Verdict:"] where out.hasPrefix(label) {
            out = String(out.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
        }
        if out.count > 2, out.first == "\"", out.last == "\"" { out = String(out.dropFirst().dropLast()) }
        return Self.lined(out)
    }

    /// Bullets a model wrote on one line ("The verdict. - First. - Second.") each on a line of
    /// their own: a rewrite comes back inside a JSON string, where a model often leaves out the
    /// newlines, and the list then read as one paragraph strewn with dashes.
    static func lined(_ text: String) -> String {
        guard let pattern = try? NSRegularExpression(pattern: "(?<=[.!?:)\\]])[ \\t]+[-•–][ \\t]+(?=\\S)")
        else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return pattern.stringByReplacingMatches(in: text, range: range, withTemplate: "\n- ")
    }
}
