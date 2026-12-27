import Foundation

/// Tidying without a model: free, instant, and the same on every device. Edited takes out the
/// sentences that only fill (an opener, a plan of what comes next, a recap, a closing offer); the
/// shorter stops choose whole sentences around the lead (`CleanPick`). Agents are told to lead
/// with the outcome, so the first sentence is most often the verdict.
public enum CleanRules {
    private static let openers = [
        "sure", "certainly", "absolutely", "of course", "great question", "good question", "great", "got it",
        "okay", "ok", "alright", "all right", "perfect", "excellent", "good catch", "you're right",
        "you are right", "right",
    ]

    private static let softeners = [
        "basically", "essentially", "just to be clear", "to be clear", "honestly", "in fact", "actually",
        "as you can see", "as mentioned", "as noted", "as i said", "importantly",
    ]

    private static let fillers = [
        "let me know", "feel free", "hope this helps", "i hope this helps", "happy to help", "happy to",
        "if you'd like", "if you would like", "if you want, i", "if you need anything", "i can also",
        "i could also", "i'm happy to", "i am happy to", "let me know if", "don't hesitate",
    ]

    private static let narration = [
        "let me ", "i'll ", "i will ", "i'm going to ", "i am going to ", "now i'll ", "now let me ", "next, i'll ",
        "next i'll ", "first, i'll ", "first i'll ", "first, let me ", "now, let me ", "okay, let me ", "ok, let me ",
        "i'm now ", "i am now ", "now ", "next, ", "time to ", "checking ", "looking at ", "reading ",
    ]

    private static let recaps = [
        "in summary", "to summarize", "to sum up", "in short", "overall", "tl;dr", "tldr", "recap", "in conclusion",
        "to recap", "so, to recap", "all in all",
    ]

    private static let leadIns = ["here's", "here is", "here are", "below is", "below are", "the following"]

    /// One sentence as Edited keeps it: nil when it only fills, the sentence without its opener
    /// or softener otherwise. A question is never filler, and a recap goes only past the first
    /// block of a reply long enough to have something to recap (`isLast`).
    public static func edit(_ sentence: String, isNarration: Bool, isLast: Bool, sentenceCount: Int) -> String? {
        let dropsRecaps = isLast && sentenceCount > 6
        return edits[(isNarration ? 1 : 0) + (dropsRecaps ? 2 : 0)].value(of: sentence) {
            readEdit($0, isNarration: isNarration, dropsRecaps: dropsRecaps)
        }
    }

    /// What became of each sentence, a table for each way one is read: as an answer's or as
    /// narration, with its recaps kept or gone.
    private static let edits = (0..<4).map { _ in CleanMemo<String?>() }

    private static func readEdit(_ sentence: String, isNarration: Bool, dropsRecaps: Bool) -> String? {
        let plain = CleanText.plain(sentence).trimmingCharacters(in: .whitespaces)
        let lower = plain.lowercased()
        if plain.hasSuffix("?") { return sentence }
        if fillers.contains(where: { lower.hasPrefix($0) }) { return nil }
        if isNarration, narration.contains(where: { lower.hasPrefix($0) }), CleanFacts(plain).isEmpty { return nil }
        if dropsRecaps, recaps.contains(where: { lower.hasPrefix($0 + ",") || lower.hasPrefix($0 + ":") }) { return nil }
        if leadIns.contains(where: { lower.hasPrefix($0 + " ") }), plain.hasSuffix(":"), CleanText.words(plain) <= 8 {
            return nil
        }
        let out = Self.withoutLead(sentence)
        return CleanText.words(out) == 0 ? nil : out
    }

    /// The words a sentence loses from its front, in the order they are looked for.
    private static let leads = openers + softeners

    private static func withoutLead(_ sentence: String) -> String {
        let lower = sentence.lowercased()
        for word in leads where lower.hasPrefix(word) {
            if let trimmed = Self.dropping(word, from: sentence) { return trimmed }
        }
        return sentence
    }

    /// The sentence without the word it begins with and the punctuation after it, its first letter
    /// raised; nil where no punctuation follows, since the word is then a part of what it says.
    private static func dropping(_ word: String, from sentence: String) -> String? {
        var rest = sentence.dropFirst(word.count)
        guard let next = rest.first, ",!.—–-:".contains(next) else { return nil }
        rest = rest.drop { ",!.—–-: ".contains($0) }
        guard let first = rest.first else { return "" }
        return first.uppercased() + rest.dropFirst()
    }

    /// Edited: every block, every sentence that is not filler, word for word.
    public static func edited(_ blocks: [CleanBlock], isNarration: Bool) -> [CleanBlock] {
        let total = blocks.reduce(0) { $0 + ($1.isVerbatim ? 0 : CleanText.sentences($1.body).count) }
        var out: [CleanBlock] = []
        for (index, block) in blocks.enumerated() {
            guard !block.isVerbatim, !block.isHeading, block.kind != .rule else {
                out.append(block)
                continue
            }
            let sentences = CleanText.sentences(block.body)
            let kept = sentences.compactMap { sentence in
                edit(sentence, isNarration: isNarration, isLast: index > 0, sentenceCount: total)
            }
            guard !kept.isEmpty else { continue }
            var edited = block
            edited.body = kept.count == sentences.count && kept == sentences ? block.body : kept.joined(separator: " ")
            out.append(edited)
        }
        return CleanDecisions.droppingEmptySections(out)
    }

    /// A stop that rewrites, done without a model: whole sentences chosen by `CleanPick`, never a
    /// clipped one, the lead always among them. Briefing keeps the reply's headings and items,
    /// Telegram and Grunt read as one paragraph. `keeps` stay in place, and `focus`, the questions
    /// the reply ends on, pulls in the sentences they lean on.
    public static func shortened(
        _ blocks: [CleanBlock], level: CleanLevel, keeps: Set<CleanKeep> = [], focus: [String] = []
    ) -> [CleanBlock] {
        let prose = edited(blocks, isNarration: false).filter { !$0.isVerbatim && $0.kind != .rule }
        guard let ceiling = level.wordCeiling, let lead = prose.firstIndex(where: { !$0.isHeading }) else {
            return prose
        }
        return CleanPick.shortened(prose, lead: lead, level: level, ceiling: ceiling, keeps: keeps, focus: focus)
    }

    /// A sentence without a bold label before it, for a line that stands alone.
    static func unlabelled(_ sentence: String) -> String {
        guard sentence.hasPrefix("**"), let close = sentence.range(of: "**", range: sentence.index(sentence.startIndex, offsetBy: 2)..<sentence.endIndex)
        else { return sentence }
        let label = sentence[sentence.index(sentence.startIndex, offsetBy: 2)..<close.lowerBound]
        guard label.hasSuffix(":") else { return sentence }
        return sentence[close.upperBound...].trimmingCharacters(in: .whitespaces)
    }
}
