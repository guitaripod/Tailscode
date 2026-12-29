import Foundation

/// A question a reply asks the person, with the answers it offers as buttons. Read from the agent's
/// own words, never written by a model, so a button says only what the agent offered.
public struct CleanDecision: Sendable, Equatable, Hashable, Codable {
    public struct Option: Sendable, Equatable, Hashable, Codable {
        /// What the button says: the option without its parentheses, whole; the button wraps it.
        public let label: String
        /// What the answer says: the option as the agent wrote it.
        public let answer: String
    }

    /// The question, word for word.
    public let question: String
    /// What the question is about, when the agent named it before a colon ("Show page").
    public let topic: String?
    /// The answers offered, or Yes and No for a question that offers none; empty when the
    /// question can only be answered in words.
    public let options: [Option]

    /// The question as a card asks it: without the topic before its colon, which the card shows
    /// in a capsule of its own.
    public var asked: String {
        guard let topic, question.hasPrefix(topic) else { return question }
        let rest = question.dropFirst(topic.count).drop { ": *".contains($0) }
        return rest.isEmpty ? question : String(rest)
    }

    public var isYesNo: Bool { options.count == 2 && options[0].answer == Self.yes && options[1].answer == Self.no }

    static var yes: String { Localized.text("Yes") }
    static var no: String { Localized.text("No") }
}

/// The questions in a reply and the reply without them.
public enum CleanDecisions {
    public static let most = 4
    /// Words a button may hold; a longer alternative is a sentence, answered in words.
    static let longestLabel = 10

    /// Finds the questions a reply ends on. A question is a sentence ending in a question mark in
    /// the last stretch of the reply or under a heading that asks for something; one in a code
    /// block, a table or a quote is not the agent asking.
    public static func read(_ blocks: [CleanBlock]) -> (decisions: [CleanDecision], rest: [CleanBlock]) {
        guard !blocks.contains(where: { Self.leaksTemplate($0.body) }) else { return ([], blocks) }
        var decisions: [CleanDecision] = []
        var rest: [CleanBlock] = []
        let tail = max(0, blocks.count - max(3, blocks.count * 2 / 5))
        var asking = false
        for (index, block) in blocks.enumerated() {
            if block.isHeading { asking = Self.asksFor(block.body) }
            guard !block.isVerbatim, block.kind != .quote, !block.isHeading, !Self.isPutToAModel(block.body), index >= tail || asking,
                decisions.count < most
            else {
                rest.append(block)
                continue
            }
            var kept: [String] = []
            let sentences = CleanText.sentences(block.body)
            for sentence in sentences {
                if decisions.count < most, let decision = Self.decision(sentence, topic: block.isItem ? Self.topic(of: block.body) : nil) {
                    decisions.append(decision)
                } else {
                    kept.append(sentence)
                }
            }
            if kept.count == sentences.count {
                rest.append(block)
            } else if !kept.isEmpty, !Self.isLeadIn(kept) {
                var trimmed = block
                trimmed.body = kept.joined(separator: " ")
                rest.append(trimmed)
            }
        }
        return (decisions, Self.droppingEmptySections(rest))
    }

    /// A paragraph that opens with a handle is one model speaking to another (docs/guests.md), so
    /// what it asks is not the person's to answer.
    static func isPutToAModel(_ body: String) -> Bool {
        let bare = body.drop { $0 == "*" || $0 == "_" || $0.isWhitespace }
        guard bare.first == "@", let next = bare.dropFirst().first else { return false }
        return next.isLetter || next.isNumber
    }

    /// A reply carrying the model's own chat-template tags (`</reasoning_end>`, `<tool call>`) is a
    /// model talking to itself, so its questions are never the person's to answer.
    static func leaksTemplate(_ body: String) -> Bool {
        guard body.utf8.contains(UInt8(ascii: "<")) else { return false }
        let lower = body.lowercased()
        return ["</reasoning_end>", "<reasoning_end>", "<tool call>", "<tool_call>", "</tool_call>", "<assistant>",
            "</assistant>", "<|im_start|>", "<|im_end|>", "<｜end▁of▁sentence｜>", "<｜assistant｜>"].contains {
            lower.contains($0)
        }
    }

    private static func asksFor(_ heading: String) -> Bool {
        let lower = heading.lowercased()
        return ["decision", "question", "need from you", "your call", "up to you", "open", "choose"].contains {
            lower.contains($0)
        }
    }

    /// A label left behind by a question taken out of a list item ("**Show page:**").
    private static func isLeadIn(_ kept: [String]) -> Bool {
        let joined = CleanText.plain(kept.joined(separator: " ")).trimmingCharacters(in: .whitespaces)
        return joined.hasSuffix(":") && CleanText.words(joined) <= 6
    }

    /// Headings with nothing left under them go too.
    static func droppingEmptySections(_ blocks: [CleanBlock]) -> [CleanBlock] {
        var out: [CleanBlock] = []
        for block in blocks {
            if block.isHeading, let last = out.last, last.isHeading { out.removeLast() }
            out.append(block)
        }
        if let last = out.last, last.isHeading { out.removeLast() }
        return out
    }

    private static func topic(of body: String) -> String? {
        let plain = CleanText.plain(body)
        guard let colon = plain.firstIndex(of: ":") else { return nil }
        let head = plain[..<colon].trimmingCharacters(in: .whitespaces)
        guard !head.isEmpty, CleanText.words(head) <= 5, !head.contains("?") else { return nil }
        return head
    }

    /// One question with its options, nil when the sentence asks nothing.
    static func decision(_ sentence: String, topic itemTopic: @autoclosure () -> String?) -> CleanDecision? {
        guard sentence.utf8.contains(UInt8(ascii: "?")) else { return nil }
        var plain = CleanText.plain(sentence).trimmingCharacters(in: .whitespaces)
        while let last = plain.last, "\"'”’)*".contains(last) { plain.removeLast() }
        guard plain.hasSuffix("?"), CleanText.words(plain) >= 2 else { return nil }
        var topic = itemTopic()
        var body = String(plain.dropLast()).trimmingCharacters(in: .whitespaces)
        if let colon = body.firstIndex(of: ":") {
            let head = body[..<colon].trimmingCharacters(in: .whitespaces)
            if !head.isEmpty, CleanText.words(head) <= 5 {
                topic = topic ?? head
                body = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let question = CleanText.plain(sentence).trimmingCharacters(in: .whitespaces)
        return CleanDecision(question: question, topic: topic, options: Self.options(body))
    }

    /// The words that ask the person to do something rather than to decide something.
    private static let requestOpeners = [
        "can you", "could you", "would you", "will you", "please", "would you mind", "can u", "could u",
    ]

    /// The words a request ends on when it waits for word back that it is done.
    private static let reportBack = [
        "tell me when", "tell me once", "let me know when", "let me know once", "say done", "reply done",
        "tell me it's done", "tell me done", "and tell me", "and let me know", "when it's done", "once it's done",
        "when done", "once done",
    ]

    /// The answers a question offers (``CleanAlternatives``), or Yes and No for a question that
    /// offers no alternatives; none for a question asking for words ("Which port?").
    static func options(_ whole: String) -> [CleanDecision.Option] {
        let body = CleanAlternatives.withoutLeadIn(whole)
        let parts = CleanAlternatives.read(body)
        if parts.count >= 2 {
            let options = parts.map { CleanDecision.Option(label: Self.label($0), answer: $0) }
            return options.contains { CleanText.words($0.label) > Self.longestLabel } ? [] : options
        }
        if CleanAlternatives.offersChoice(body) { return [] }
        let lower = body.lowercased()
        if CleanAlternatives.openOpeners.contains(where: { lower.hasPrefix($0 + " ") }) { return [] }
        if let request = Self.request(lower) { return request }
        return [
            CleanDecision.Option(label: CleanDecision.yes, answer: CleanDecision.yes),
            CleanDecision.Option(label: CleanDecision.no, answer: CleanDecision.no),
        ]
    }

    /// A sentence asking the person to do something: Yes and No would answer a question nobody
    /// asked, so one that waits for word back gets a single Done and any other is answered in words.
    /// An offer ("would you like…") is still a yes or no.
    private static func request(_ lower: String) -> [CleanDecision.Option]? {
        let asksToAct =
            requestOpeners.contains { lower.hasPrefix($0 + " ") } && !lower.hasPrefix("would you like")
        let waitsForWord = reportBack.contains { lower.contains($0) }
        guard asksToAct || waitsForWord else { return nil }
        guard waitsForWord else { return [] }
        let done = Localized.text("Done")
        return [CleanDecision.Option(label: done, answer: done)]
    }

    /// The option as a button: parentheses out, and short.
    static func label(_ option: String) -> String {
        var out = ""
        var depth = 0
        for char in option {
            if char == "(" { depth += 1 } else if char == ")" { depth = max(0, depth - 1) } else if depth == 0 {
                out.append(char)
            }
        }
        out = out.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
        if let first = out.first, first.isLowercase { out = first.uppercased() + out.dropFirst() }
        return out
    }

    /// The reply a person's picks make: a lone question's pick alone, since the agent asked just the
    /// one thing; otherwise one line per question answered, the topic first when it has one, the
    /// question itself for a Yes or No without one.
    public static func answer(_ picks: [Int: String], to decisions: [CleanDecision]) -> String {
        var lines: [String] = []
        for (index, decision) in decisions.enumerated() {
            guard let pick = picks[index] else { continue }
            if decisions.count == 1 {
                lines.append(pick)
            } else if let topic = decision.topic {
                lines.append("\(topic): \(pick)")
            } else if decision.isYesNo {
                lines.append("\(pick): \(decision.question)")
            } else {
                lines.append(pick)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// What the person says by handing every question back.
    public static var yourCall: String { Localized.text("Your call") }

    public static var yourCallAnswer: String { Localized.text("You decide. Go with what you think is best.") }
}
