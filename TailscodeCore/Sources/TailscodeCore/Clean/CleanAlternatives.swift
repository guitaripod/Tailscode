import Foundation

/// The answers a question offers, read from its own words: "A, B, or C", "A or B", the list after
/// a colon, "like" or "such as", and clauses turned into what the person would say back ("are you
/// congested" answers as "I'm congested"). The question's own stem never stands as an answer.
enum CleanAlternatives {
    /// More alternatives than this and the sentence is listing things, not offering a choice.
    static let most = 8

    static func read(_ body: String) -> [String] {
        var pieces = Self.split(body, on: " or ").map(Self.tidy).filter { !$0.isEmpty }
        if pieces.count >= 2, let last = pieces.last, fillers.contains(last.lowercased()) { pieces.removeLast() }
        guard pieces.count >= 2 else { return [] }
        var items = Self.listed(pieces[0]) + pieces.dropFirst()
        guard items.count >= 2, items.count <= most, !Self.opensOpen(items[0]),
            !items.contains(where: Self.isBareAsk)
        else { return [] }
        let later = Array(items.dropFirst())
        if later.contains(where: { CleanClause($0) != nil }) {
            let first = CleanClause(items[0])?.statement ?? Self.stemless(items[0], beside: later)
            return Self.withoutSetUp([first] + later.map { CleanClause($0)?.statement ?? $0 })
        }
        items[0] = Self.fromNumber(Self.stemless(items[0], beside: later), beside: later)
        let answers = items.filter { !$0.isEmpty }
        guard !answers.contains(where: Self.stillAsks), !Self.opensAsking(answers[0]) else { return [] }
        return Self.withoutSetUp(answers)
    }

    /// Whether the words offer alternatives at all: an " or " with something real after it. A
    /// question that offers them but cannot be read apart is answered in words, never Yes or No.
    static func offersChoice(_ body: String) -> Bool {
        let pieces = Self.split(body, on: " or ").map(Self.tidy).filter { !$0.isEmpty }
        guard pieces.count >= 2, let last = pieces.last else { return false }
        return !fillers.contains(last.lowercased()) && !Self.isBareAsk(last)
    }

    /// A first alternative that still opens on the asking verb ("do kept pictures stay open") was
    /// not read apart from its question, so it never stands on a button.
    private static func opensAsking(_ answer: String) -> Bool {
        guard let word = answer.split(separator: " ").first else { return false }
        return CleanClause.auxiliaries.contains(word.lowercased())
    }

    /// Beside alternatives that are numbers ("8"), the first starts at its own number: "Free cap
    /// of 12 keeps" offers "12 keeps".
    private static func fromNumber(_ first: String, beside later: [String]) -> String {
        guard !later.isEmpty, later.allSatisfy({ $0.first?.isNumber == true }) else { return first }
        let words = first.split(separator: " ").map(String.init)
        guard let start = words.firstIndex(where: { $0.first?.isNumber == true }), start > 0 else { return first }
        return words[start...].joined(separator: " ")
    }

    /// Breaks that can end the words setting a question up and start the first answer.
    private static let setUpBreaks = [" — ", " – ", " -- ", " - ", "; ", ": ", ", "]

    /// A first answer that still carries the statement setting the question up ("The only call
    /// left is the 74M cache — clear it", beside "leave it") keeps only what follows its last
    /// break; with no break to cut at, the question is answered in words.
    private static func withoutSetUp(_ answers: [String]) -> [String] {
        guard answers.count >= 2, let first = answers.first else { return answers }
        let longest = answers.dropFirst().map(CleanText.words).max() ?? 0
        let bound = max(longest * 2, 4)
        guard CleanText.words(first) >= 8, CleanText.words(first) > bound else { return answers }
        let tails = setUpBreaks.compactMap { mark -> String? in
            let parts = Self.split(first, on: mark)
            guard parts.count >= 2, let tail = parts.last.map(Self.tidy), !tail.isEmpty else { return nil }
            return tail
        }
        guard let tail = tails.filter({ CleanText.words($0) <= bound }).min(by: { CleanText.words($0) < CleanText.words($1) })
        else { return [] }
        return [tail] + answers.dropFirst()
    }

    /// An answer that still holds the asking words ("…phone, shall I cut a build"): the question
    /// was not read apart, so it is answered in words rather than with its own words on a button.
    private static func stillAsks(_ answer: String) -> Bool {
        let lower = " " + answer.lowercased() + " "
        return askingOpeners.contains { lower.contains(" \($0) ") && !lower.hasPrefix(" \($0) ") }
            || lower.contains("?")
    }

    /// Words after a last " or " that round a sentence off rather than offer something ("or not").
    private static let fillers: Set<String> = ["not", "no", "so", "two", "something", "whatever", "similar"]

    /// The words that open a question asking for words rather than a pick.
    static let openOpeners = ["what", "which", "where", "when", "who", "how", "why"]

    /// The words that only ask, taken off the first option ("Should I ship A, or B?"), longest
    /// first so the whole of one comes off.
    private static let askingOpeners = [
        "would you like me to", "do you want me to", "would you rather", "would you prefer", "do you prefer",
        "do you want", "would you like", "want me to", "should i", "shall i", "can i", "may i", "is it",
        "is this", "is that", "are we", "do we", "do i", "should we", "shall we",
    ].sorted { $0.count > $1.count }

    /// What joins a stem to the list it introduces.
    private static let markers = [
        ": ", ", like ", ", such as ", " such as ", ", e.g. ", " e.g. ", ", for example ", ", for instance ",
        ", including ",
    ]

    /// Words a list item never starts with: a comma before one of these is the sentence going on.
    private static let continuations: Set<String> = [
        "which", "who", "that", "since", "because", "so", "but", "if", "when", "though", "although", "as", "and",
        "then", "otherwise", "unless", "while",
    ]

    /// The first piece carries the question's stem. A list it introduces with a colon, "like" or
    /// "such as" opens into its items and the stem goes; so does a "which" or "what" stem before a
    /// comma list. Words before the comma the question starts at are a preamble and go too.
    static func listed(_ whole: String) -> [String] {
        let piece = Self.withoutLeadIn(whole)
        if let list = Self.afterMarker(piece) { return Self.split(list, on: ",").map(Self.tidy).filter { !$0.isEmpty } }
        var parts = Self.split(piece, on: ",").map(Self.tidy).filter { !$0.isEmpty }
        guard parts.count >= 2 else { return [piece] }
        if let start = parts.lastIndex(where: Self.asks), start > 0 {
            parts = parts[start...].map(Self.withoutConjunction)
        }
        while parts.count >= 2, Self.setsCondition(parts[0]) { parts.removeFirst() }
        guard parts.count >= 2 else { return parts }
        if Self.opensOpen(parts[0]) { return Array(parts.dropFirst()) }
        let items = parts.dropFirst()
        guard items.allSatisfy({ CleanText.words($0) <= 6 && !Self.continues($0) }) else { return [piece] }
        return parts
    }

    /// What a dash or a semicolon sets before the question goes ("Both need a build — shall I cut
    /// one now"): the question starts at the last break after which the words ask.
    static func withoutLeadIn(_ piece: String) -> String {
        var parts = [piece]
        for mark in [" — ", " – ", " -- ", " - ", "; ", "—", "–"] {
            parts = parts.flatMap { Self.split($0, on: mark) }
        }
        parts = parts.map(Self.tidy).filter { !$0.isEmpty }
        guard parts.count >= 2, let start = parts.lastIndex(where: Self.asks), start > 0 else { return piece }
        return Self.withoutConjunction(parts[start...].joined(separator: " — "))
    }

    /// The first alternative without the words that only ask, so it reads like the others: an
    /// opener comes off ("should I"), and a clause's verb with it when the others are things
    /// ("Do you have a fever, or a cough?" offers "a fever"). A question about the person that
    /// cannot lose its stem becomes their answer instead ("I can run the tests").
    static func stemless(_ first: String, beside later: [String]) -> String {
        let lower = first.lowercased()
        if let opener = askingOpeners.first(where: { lower.hasPrefix($0 + " ") }) {
            let rest = Self.dropping(["me to", "to"], from: Self.tidy(String(first.dropFirst(opener.count + 1))))
            return Self.thing(rest, beside: later) ?? rest
        }
        guard let clause = CleanClause(first) else { return first }
        if let thing = Self.thing(clause.rest, beside: later) { return thing }
        return clause.subject == "you" ? clause.statement : clause.rest
    }

    /// The alternative cut down to the thing it names when every other alternative is a thing
    /// ("use Redis" beside "Postgres" offers "Redis"), nil when it is not one or they are not.
    private static func thing(_ text: String, beside later: [String]) -> String? {
        guard !later.isEmpty, later.allSatisfy(Self.namesAThing) else { return nil }
        var words = text.split(separator: " ").map(String.init)
        for _ in 0..<3 {
            guard let word = words.first else { return nil }
            if Self.isThingWord(word) { return words.joined(separator: " ") }
            words.removeFirst()
        }
        return nil
    }

    private static let determiners: Set<String> = [
        "a", "an", "the", "some", "any", "my", "your", "our", "their", "this", "that", "these", "those", "each",
        "every", "both", "all", "no", "none", "one", "two", "three", "neither", "either",
    ]

    private static func namesAThing(_ text: String) -> Bool {
        guard let word = text.split(separator: " ").first else { return false }
        return Self.isThingWord(String(word))
    }

    /// A word that starts a thing: a determiner, a number, a name or something quoted.
    private static func isThingWord(_ word: String) -> Bool {
        guard let first = word.first else { return false }
        return determiners.contains(word.lowercased()) || first.isUppercase || first.isNumber
            || "`\"'“‘".contains(first)
    }

    private static func asks(_ part: String) -> Bool {
        let lower = Self.withoutConjunction(part).lowercased()
        return askingOpeners.contains { lower.hasPrefix($0 + " ") } || CleanClause(Self.withoutConjunction(part)) != nil
    }

    /// Words that open a condition set before the question ("If Premium lapses"), never an answer.
    private static let conditions: Set<String> = [
        "if", "when", "once", "after", "before", "unless", "since", "while", "although", "though", "until",
        "assuming", "given",
    ]

    private static func setsCondition(_ part: String) -> Bool {
        guard let word = part.split(separator: " ").first else { return false }
        return conditions.contains(word.lowercased())
    }

    private static func continues(_ part: String) -> Bool {
        guard let word = part.split(separator: " ").first else { return false }
        return continuations.contains(word.lowercased())
    }

    private static func opensOpen(_ text: String) -> Bool {
        let lower = text.lowercased()
        return openOpeners.contains { lower.hasPrefix($0 + " ") }
    }

    /// "or should I?": a piece that only asks, with nothing to pick.
    private static func isBareAsk(_ text: String) -> Bool {
        let words = text.lowercased().split(separator: " ").map(String.init)
        return words.count == 2 && CleanClause.auxiliaries.contains(words[0]) && CleanClause.pronouns.contains(words[1])
    }

    private static func withoutConjunction(_ text: String) -> String {
        Self.dropping(["so", "and", "but", "then", "or"], from: text)
    }

    private static func dropping(_ leads: [String], from text: String) -> String {
        let lower = text.lowercased()
        guard let lead = leads.first(where: { lower.hasPrefix($0 + " ") }) else { return text }
        return String(text.dropFirst(lead.count + 1))
    }

    /// The text after the first marker that sits outside parentheses, nil without one.
    private static func afterMarker(_ text: String) -> String? {
        let chars = Array(text)
        let lower = chars.map { char -> Character in
            let folded = String(char).lowercased()
            return folded.count == 1 ? Character(folded) : char
        }
        var depth = 0
        for index in lower.indices {
            if lower[index] == "(" { depth += 1 }
            if lower[index] == ")" { depth = max(0, depth - 1) }
            guard depth == 0 else { continue }
            for marker in markers where Self.matches(Array(marker), in: lower, at: index) {
                let rest = Self.tidy(String(chars[(index + marker.count)...]))
                return rest.isEmpty ? nil : rest
            }
        }
        return nil
    }

    private static func matches(_ needle: [Character], in chars: [Character], at index: Int) -> Bool {
        guard index + needle.count <= chars.count else { return false }
        return chars[index..<(index + needle.count)].elementsEqual(needle)
    }

    /// Splits on a separator outside parentheses.
    static func split(_ text: String, on separator: String) -> [String] {
        guard text.contains(separator) else { return [text] }
        let needle = Array(separator)
        let chars = Array(text)
        var pieces: [String] = []
        var current = ""
        var depth = 0
        var index = 0
        while index < chars.count {
            let char = chars[index]
            if char == "(" { depth += 1 }
            if char == ")" { depth = max(0, depth - 1) }
            if depth == 0, Self.matches(needle, in: chars, at: index) {
                pieces.append(current)
                current = ""
                index += needle.count
                continue
            }
            current.append(char)
            index += 1
        }
        pieces.append(current)
        return pieces
    }

    static func tidy(_ text: String) -> String {
        var out = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = out.last, ",;:.".contains(last) { out.removeLast() }
        while let first = out.first, ",;:".contains(first) { out.removeFirst() }
        return out.trimmingCharacters(in: .whitespaces)
    }
}

/// A yes-or-no clause ("are you congested", "does the mouth look normal") and the statement that
/// answers it yes, in the person's own voice: the agent's "you" is the person's "I", the agent's
/// "I" is the person's "you", and what the agent asks to do itself is said back as the doing.
struct CleanClause {
    static let auxiliaries: Set<String> = [
        "do", "does", "did", "is", "are", "was", "were", "am", "has", "have", "had", "can", "could", "should",
        "shall", "will", "would", "may", "might", "must",
    ]
    static let pronouns: Set<String> = [
        "you", "i", "we", "it", "this", "that", "they", "he", "she", "there", "anything", "something",
        "everything", "nothing", "anyone", "someone",
    ]
    private static let owners: Set<String> = ["the", "your", "my", "our", "their"]
    /// Words that sit between "the" and the thing it names ("the next release"), so the subject
    /// runs one word further.
    private static let describers: Set<String> = [
        "next", "new", "old", "current", "last", "first", "second", "same", "other", "whole", "main", "latest",
        "previous", "final", "existing", "full", "public", "internal", "local", "remote", "live", "nightly",
    ]

    let aux: String
    let subject: String
    let rest: String

    init?(_ text: String) {
        let words = text.split(separator: " ").map(String.init)
        guard words.count >= 3, Self.auxiliaries.contains(words[0].lowercased()) else { return nil }
        let lead = words[1].lowercased()
        let subjectLength: Int
        if Self.pronouns.contains(lead) {
            subjectLength = 1
        } else if Self.owners.contains(lead), words.count >= 4 {
            subjectLength = Self.describers.contains(words[2].lowercased()) && words.count >= 5 ? 3 : 2
        } else {
            return nil
        }
        aux = words[0].lowercased()
        subject = words[1..<(1 + subjectLength)].joined(separator: " ").lowercased()
        rest = words[(1 + subjectLength)...].joined(separator: " ")
    }

    /// The clause said back as its yes.
    var statement: String {
        switch subject {
        case "you": return Self.forPerson(aux: aux, rest: rest)
        case "i": return aux == "am" ? "you're \(rest)" : (aux == "do" ? "you \(rest)" : rest)
        case "we":
            if ["are", "were"].contains(aux) { return "we \(aux) \(rest)" }
            return aux == "do" ? "we \(rest)" : rest
        default: return Self.forThing(subject: subject, aux: aux, rest: rest)
        }
    }

    /// "would you like me to push it" asks the person to let the agent act: the answer is the act.
    private static func forPerson(aux: String, rest: String) -> String {
        let lower = rest.lowercased()
        for lead in ["want me to ", "like me to ", "need me to "] where lower.hasPrefix(lead) {
            return String(rest.dropFirst(lead.count))
        }
        switch aux {
        case "are": return "I'm \(rest)"
        case "were": return "I was \(rest)"
        case "have": return "I've \(rest)"
        case "do": return "I \(rest)"
        default: return "I \(aux) \(rest)"
        }
    }

    private static func forThing(subject: String, aux: String, rest: String) -> String {
        switch aux {
        case "is" where ["it", "that", "there"].contains(subject): return "\(subject)'s \(rest)"
        case "do": return "\(subject) \(rest)"
        case "does": return "\(subject) \(Self.thirdPerson(rest))"
        default: return "\(subject) \(aux) \(rest)"
        }
    }

    /// The verb the clause starts on, for "it" or "the mouth": "look" becomes "looks".
    private static func thirdPerson(_ rest: String) -> String {
        var words = rest.split(separator: " ", maxSplits: 1).map(String.init)
        guard let verb = words.first?.lowercased() else { return rest }
        let irregular = ["have": "has", "do": "does", "go": "goes", "be": "is"]
        if let form = irregular[verb] {
            words[0] = form
        } else if ["s", "sh", "ch", "x", "z", "o"].contains(where: { verb.hasSuffix($0) }) {
            words[0] = verb + "es"
        } else if verb.hasSuffix("y"), let before = verb.dropLast().last, !"aeiou".contains(before) {
            words[0] = verb.dropLast() + "ies"
        } else {
            words[0] = verb + "s"
        }
        return words.joined(separator: " ")
    }
}
