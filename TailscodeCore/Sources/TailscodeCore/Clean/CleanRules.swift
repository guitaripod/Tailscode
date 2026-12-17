import Foundation

/// Tidying without a model: free, instant, and the same on every device. Edited takes out the
/// sentences that only fill (an opener, a plan of what comes next, a recap, a closing offer); the
/// shorter stops keep the reply's lead and its labels. Agents are told to lead with the outcome,
/// so the first sentence is most often the verdict.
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
        let plain = CleanText.plain(sentence).trimmingCharacters(in: .whitespaces)
        let lower = plain.lowercased()
        if plain.hasSuffix("?") { return sentence }
        if fillers.contains(where: { lower.hasPrefix($0) }) { return nil }
        if isNarration, narration.contains(where: { lower.hasPrefix($0) }), CleanFacts(plain).isEmpty { return nil }
        if isLast, sentenceCount > 6, recaps.contains(where: { lower.hasPrefix($0 + ",") || lower.hasPrefix($0 + ":") }) {
            return nil
        }
        if leadIns.contains(where: { lower.hasPrefix($0 + " ") }), plain.hasSuffix(":"), CleanText.words(plain) <= 8 {
            return nil
        }
        var out = sentence
        for word in openers + softeners {
            if let trimmed = Self.dropping(word, from: out) {
                out = trimmed
                break
            }
        }
        if CleanText.words(out) == 0 { return nil }
        return out
    }

    /// The sentence without a leading word and the punctuation after it, its first letter raised.
    private static func dropping(_ word: String, from sentence: String) -> String? {
        let lower = sentence.lowercased()
        guard lower.hasPrefix(word) else { return nil }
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

    /// A stop that rewrites, done without a model: the lead and the labels.
    ///
    /// Briefing keeps the lead's first two sentences, every heading with something under it, each
    /// top-level item's label and first sentence (nested items go), and a later paragraph's first
    /// sentence, until the stop's words are spent. A block that no longer fits is kept at whole
    /// sentences, never clipped mid-clause: a fallback that ends mid-sentence reads as a truncated
    /// answer. Telegram keeps the lead alone, Grunt its first sentence clipped to a line.
    public static func shortened(_ blocks: [CleanBlock], level: CleanLevel) -> [CleanBlock] {
        let prose = edited(blocks, isNarration: false).filter { !$0.isVerbatim && $0.kind != .rule }
        guard let ceiling = level.wordCeiling, let leadIndex = prose.firstIndex(where: { !$0.isHeading }) else {
            return prose
        }
        let lead = prose[leadIndex]
        let leadSentences = CleanText.sentences(lead.body)
        switch level {
        case .grunt:
            let first = leadSentences.first ?? lead.body
            return [CleanBlock(kind: .paragraph, body: CleanText.clip(Self.unlabelled(first), words: ceiling))]
        case .telegram:
            var words = 0
            var kept: [String] = []
            for sentence in leadSentences {
                let count = CleanText.words(sentence)
                if !kept.isEmpty && (kept.count >= 2 || words + count > ceiling) { break }
                kept.append(kept.isEmpty ? CleanText.clip(sentence, words: ceiling) : sentence)
                words += count
            }
            return [CleanBlock(kind: .paragraph, body: kept.joined(separator: " "))]
        default:
            var out: [CleanBlock] = []
            var words = 0
            var items = 0
            for (index, block) in prose.enumerated() {
                var body: String
                switch block.kind {
                case .heading:
                    out.append(block)
                    continue
                case .item(let depth, _):
                    guard depth == 0, items < 6 else { continue }
                    items += 1
                    body = Self.firstSentence(of: block.body)
                case .paragraph where index == leadIndex:
                    body = leadSentences.prefix(2).joined(separator: " ")
                default:
                    body = Self.firstSentence(of: block.body)
                }
                let count = CleanText.words(body)
                if words + count > ceiling {
                    let room = ceiling - words
                    guard room >= 6 else { break }
                    let kept = Self.sentencesFitting(body, room: room)
                    guard !kept.isEmpty else { continue }
                    body = kept.joined(separator: " ")
                }
                words += CleanText.words(body)
                var shortened = block
                shortened.body = body
                out.append(shortened)
                if words >= ceiling { break }
            }
            return CleanDecisions.droppingEmptySections(out)
        }
    }

    /// A list item's label and its first sentence, or a paragraph's first sentence.
    static func firstSentence(of body: String) -> String {
        CleanText.sentences(body).first ?? body
    }

    /// The whole sentences of `body` that fit `room` words, from its first: the first alone and it
    /// still does not fit keeps nothing, and the caller skips the block rather than clip it.
    static func sentencesFitting(_ body: String, room: Int) -> [String] {
        var kept: [String] = []
        var words = 0
        for sentence in CleanText.sentences(body) {
            let count = CleanText.words(sentence)
            if words + count > room { break }
            kept.append(sentence)
            words += count
        }
        return kept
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
