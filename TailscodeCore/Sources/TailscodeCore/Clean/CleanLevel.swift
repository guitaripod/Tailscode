import Foundation

/// How much of an agent's reply a person reads: one stop on the Clean slider. Each stop says three
/// things at once, what the agent is asked to write (`CleanBrief`), what this device does to what
/// it wrote (`CleanDesk`), and how the transcript around it is set.
public enum CleanLevel: Int, Sendable, CaseIterable, Codable, Comparable, Hashable {
    case everyWord = 0
    case edited = 1
    case briefing = 2
    case telegram = 3
    case grunt = 4

    public static func < (lhs: CleanLevel, rhs: CleanLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The stop's id in settings files and in a custom name, never renamed.
    public var id: String {
        switch self {
        case .everyWord: "everyWord"
        case .edited: "edited"
        case .briefing: "briefing"
        case .telegram: "telegram"
        case .grunt: "grunt"
        }
    }

    public init?(id: String) {
        guard let found = Self.allCases.first(where: { $0.id == id }) else { return nil }
        self = found
    }

    public var title: String {
        switch self {
        case .everyWord: Localized.text("Every word")
        case .edited: Localized.text("Edited")
        case .briefing: Localized.text("Briefing")
        case .telegram: Localized.text("Telegram")
        case .grunt: Localized.text("Grunt")
        }
    }

    public var caption: String {
        switch self {
        case .everyWord: Localized.text("For people who read the terms.")
        case .edited: Localized.text("Same words, fewer of them.")
        case .briefing: Localized.text("Verdict, bullets, your move.")
        case .telegram: Localized.text("Two sentences. STOP.")
        case .grunt: Localized.text("Ugh. Done.")
        }
    }

    /// What the stop does, said plainly under the caption.
    public var explanation: String {
        switch self {
        case .everyWord:
            Localized.text("Replies exactly as the agent wrote them.")
        case .edited:
            Localized.text("Preamble, narration, recaps and closing offers are taken out. Every other sentence stays word for word.")
        case .briefing:
            Localized.text("The verdict and up to five bullets. Questions become buttons.")
        case .telegram:
            Localized.text("One or two sentences. Questions become buttons.")
        case .grunt:
            Localized.text("One line. Questions become buttons.")
        }
    }

    /// The most words of prose the stop leaves, kept blocks and questions not counted; nil keeps
    /// every sentence that is not filler.
    public var wordCeiling: Int? {
        switch self {
        case .everyWord, .edited: nil
        case .briefing: 120
        case .telegram: 50
        case .grunt: 16
        }
    }

    /// Whether the stop writes new sentences rather than only taking some out.
    public var rewrites: Bool { self >= .briefing }

    /// Whether questions to the person leave the prose and become buttons.
    public var asksWithButtons: Bool { self >= .briefing }

    /// Whether the words an agent says between its tool calls are hidden: the work line and
    /// Ironwit already say what it is doing.
    public var hidesNarration: Bool { self >= .briefing }

    /// Whether a run of short status lines, one message each as background work reports in, reads
    /// as its newest line with the rest folded behind its mark (`CleanUpdates`).
    public var foldsUpdates: Bool { self >= .briefing }

    public func shorter(_ steps: Int = 1) -> CleanLevel {
        CleanLevel(rawValue: min(Self.grunt.rawValue, max(0, rawValue + steps))) ?? self
    }

    public func fuller(_ steps: Int = 1) -> CleanLevel { shorter(-steps) }
}

/// What a person can ask Clean never to cut. Questions to the person and permission prompts are
/// not here because nothing ever cuts them.
public enum CleanKeep: String, Sendable, CaseIterable, Codable, Hashable {
    case code
    case numbers
    case files
    case links
    case errors

    public var title: String {
        switch self {
        case .code: Localized.text("Code & tables")
        case .numbers: Localized.text("Numbers")
        case .files: Localized.text("Files")
        case .links: Localized.text("Links")
        case .errors: Localized.text("Errors")
        }
    }
}

/// Where a reply is read, which decides whether the stop is taken one shorter.
public enum CleanSurface: Sendable, Equatable {
    /// An iPad, a Mac, a Linux desktop: the stop as chosen.
    case regular
    /// A phone: one stop shorter when the person asked for that.
    case small
}
