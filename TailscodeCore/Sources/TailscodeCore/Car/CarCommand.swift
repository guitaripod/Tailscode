import Foundation

/// What a driver says back, read against a closed set of phrases on the device. Nothing said is ever taken as more than
/// one of these: a phrase that is not one of them is words for a chat, read back before it goes, so a misheard word
/// can never become an approval.
public enum CarCommand: Sendable, Equatable {
    /// Say where everything stands.
    case status
    /// Read what the last chat spoken of said.
    case readIt
    /// Say the last line again.
    case again
    case allow
    case deny
    /// Leave what waits until the car is parked.
    case wait
    /// One of a question's options, counted from one.
    case option(Int)
    /// End the turn of the chat last spoken of.
    case stop
    /// Skip to the next thing waiting.
    case next
    /// Stop talking now.
    case quiet
    /// Drop the words about to be sent.
    case cancel
    /// Words for the chat last spoken of.
    case reply(String)

    /// What was heard, as one of the commands, or nil when nothing was said.
    public static func read(_ heard: String) -> CarCommand? {
        let original = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let plain = normalized(original)
        guard !plain.isEmpty else { return nil }
        if let found = phrases[plain] { return found }
        let polite = plain.replacingOccurrences(of: "^(please|ok|okay|hey) ", with: "", options: .regularExpression)
            .replacingOccurrences(of: " (please|now|thanks|thank you)$", with: "", options: .regularExpression)
        if let found = phrases[polite] { return found }
        if let number = option(polite) { return .option(number) }
        for prefix in ["reply", "tell it", "tell them", "say", "send", "answer"] {
            guard polite.hasPrefix(prefix + " ") else { continue }
            let words = original.split(whereSeparator: \.isWhitespace)
            let skip = prefix.split(separator: " ").count
            let rest = words.dropFirst(skip).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,:"))
            return rest.isEmpty ? nil : .reply(rest)
        }
        return .reply(original)
    }

    private static func normalized(_ text: String) -> String {
        let lowered = text.lowercased().replacingOccurrences(of: "’", with: "'")
        let kept = lowered.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "'" ? Character(scalar) : " "
        }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    private static let numbers: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "to": 2, "too": 2, "for": 4, "won": 1,
    ]

    private static func option(_ plain: String) -> Int? {
        let words = plain.split(separator: " ").map(String.init)
        let body: [String]
        switch words.first {
        case "option", "number", "choice", "pick", "choose", "the": body = Array(words.dropFirst())
        default: body = words
        }
        let trimmed = body.last == "one" && body.count == 2 && numbers[body[0]] != nil ? [body[0]] : body
        guard trimmed.count == 1, let word = trimmed.first else { return nil }
        if let value = Int(word), (1...9).contains(value) { return value }
        if words.count == 1, word == "to" || word == "too" || word == "for" || word == "won" { return nil }
        return numbers[word]
    }

    private static let phrases: [String: CarCommand] = {
        var table: [String: CarCommand] = [:]
        let groups: [(CarCommand, [String])] = [
            (.status, [
                "status", "what's happening", "whats happening", "what's going on", "whats going on", "update",
                "how are they doing", "how's it going", "hows it going", "where are we", "agents", "what's up",
            ]),
            (.readIt, [
                "read it", "read", "read that", "read it out", "read the answer", "what did it say", "what did they say",
                "read the last answer", "tell me",
            ]),
            (.again, ["again", "repeat", "say again", "say that again", "repeat that", "come again", "pardon", "what"]),
            (.allow, ["allow", "allow it", "allow once", "approve", "approve it", "allow that", "approve that"]),
            (.deny, ["deny", "deny it", "reject", "reject it", "no", "don't", "dont", "refuse", "deny that", "decline"]),
            (.wait, [
                "wait", "later", "hold", "hold it", "hold on", "not now", "wait till i park", "wait until i park",
                "when i park", "leave it", "park it",
            ]),
            (.stop, ["stop it", "stop the agent", "stop the turn", "stop working", "abort", "end the turn", "interrupt"]),
            (.next, ["next", "skip", "next one", "skip it"]),
            (.quiet, ["quiet", "be quiet", "stop", "stop talking", "silence", "shush", "shut up", "mute", "enough"]),
            (.cancel, ["cancel", "never mind", "nevermind", "forget it", "scratch that", "don't send", "dont send"]),
        ]
        for (command, list) in groups {
            for phrase in list { table[phrase] = command }
        }
        return table
    }()
}
