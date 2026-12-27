import Foundation

/// What sort of work a piece was, which its row wears as a small sign.
public enum JournalKind: String, Codable, CaseIterable, Sendable {
    case feature, repair, design, speed, writing, release, upkeep, research

    public var symbol: String {
        switch self {
        case .feature: "sparkles"
        case .repair: "wrench.adjustable"
        case .design: "paintbrush.pointed"
        case .speed: "bolt"
        case .writing: "text.quote"
        case .release: "shippingbox"
        case .upkeep: "leaf"
        case .research: "binoculars"
        }
    }

    public var title: String {
        switch self {
        case .feature: Localized.text("New")
        case .repair: Localized.text("Fixed")
        case .design: Localized.text("Design")
        case .speed: Localized.text("Faster")
        case .writing: Localized.text("Words")
        case .release: Localized.text("Released")
        case .upkeep: Localized.text("Upkeep")
        case .research: Localized.text("Found out")
        }
    }
}

/// One thing the model is asked to write for a page: a few hundred words read, one sentence
/// written. A page is a dozen of these rather than one long one, because a model this small keeps
/// a dozen facts apart only when it is shown them one at a time. Asked for four lines at once it
/// wrote each under its neighbour's name.
public struct JournalAsk: Sendable, Equatable {
    public enum Part: Hashable, Sendable {
        /// The line of one chat, by the piece's id.
        case piece(String)
        case headline
        case lede
        /// The products and features the page is about.
        case names
    }

    public let part: Part
    /// The same for every ask of its sort, so the system reads it once.
    public let rules: String
    public let evidence: String

    public init(part: Part, rules: String, evidence: String) {
        self.part = part
        self.rules = rules
        self.evidence = evidence
    }

    static let changesShown = 6
    static let titlesShown = 10

    /// - Parameter language: the language to write in, by its English name; nil for English.
    static func piece(_ piece: JournalPage.Piece, language: String?) -> JournalAsk {
        let called = JournalText.clip(JournalText.called(piece.title), 80)
        guard !piece.changes.isEmpty else {
            let question = piece.question.map { "\nAsked: " + JournalText.clip($0, 400) } ?? ""
            let answer = piece.answer.map { "\nAnswer: " + JournalText.clip($0, 700) } ?? ""
            return JournalAsk(
                part: .piece(piece.id), rules: rules(talkRules, language),
                evidence: "Called: \(called)" + question + answer)
        }
        let changes = JournalText.spread(piece.changes.map { JournalText.plain($0.subject) }, changesShown)
        return JournalAsk(
            part: .piece(piece.id), rules: rules(pieceRules, language),
            evidence: "Called: \(called)\nProject: \(piece.project ?? "")\nChanges:\n"
                + changes.map { "- " + $0 }.joined(separator: "\n"))
    }

    static func headline(_ lead: JournalPage.Piece, line: String, language: String?) -> JournalAsk {
        JournalAsk(
            part: .headline, rules: rules(headlineRules, language),
            evidence: "Work: \"\(JournalText.clip(JournalText.called(lead.title), 80))\" Result: \"\(line)\" Headline:")
    }

    static func lede(_ lines: [String], language: String?) -> JournalAsk {
        JournalAsk(
            part: .lede, rules: rules(ledeRules, language), evidence: lines.map { "- " + $0 }.joined(separator: "\n"))
    }

    static func names(_ pieces: [JournalPage.Piece]) -> JournalAsk {
        JournalAsk(
            part: .names, rules: "",
            evidence: pieces.prefix(titlesShown).map { JournalText.clip(JournalText.called($0.title), 70) }
                .joined(separator: "\n"))
    }

    private static func rules(_ rules: String, _ language: String?) -> String {
        language.map { rules + "\nWrite in \($0), and leave names as they are." } ?? rules
    }

    static let pieceRules = """
        You write a work journal. You are given what one piece of work was called and the changes it made. Say in one \
        plain sentence what it came to for somebody who uses the software.
        Pick the one result that matters most and leave the rest out. Write only what the changes say. Name the app or \
        the feature. Begin with a verb in the past tense. Do not count anything, and do not mention commits, code or \
        versions.
        """

    static let talkRules = """
        You write a work journal. You are given what somebody asked an assistant and how its answer began. Say in one \
        plain sentence what was found out or decided.
        Begin with the thing itself, as in "The ferry runs until October". Write only what the answer says. Do not count \
        anything and do not say who asked or who answered.
        """

    static let headlineRules = """
        You write the front page of a small newspaper. You are given what one piece of work was called and its result. \
        Say the result again as a headline: a short, complete sentence in the present tense, with a subject and a verb, \
        that reads well aloud.
        Keep the name of the app or the feature. Say only what the result says. Do not count anything.
        Work: "Oven timer rework" Result: "Made kitchen timers ring on the watch." Headline: Kitchen timers now ring on \
        the watch
        Work: "Ferry times" Result: "Enabled buying, refunding and sharing tickets in the ferry app." Headline: You can \
        buy, refund and share tickets in the ferry app
        Work: "Garden map" Result: "Fixed a map that stayed blank after rain." Headline: The garden map no longer goes \
        blank after rain
        """

    static let ledeRules = """
        You write the one sentence under a newspaper headline. You are given results from the same day. Join them into \
        one flowing sentence in the past tense.
        Keep every name as it is written. Leave out details rather than run long. Do not count anything and do not add \
        anything.
        """
}
