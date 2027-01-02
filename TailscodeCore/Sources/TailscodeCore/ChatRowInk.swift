import Foundation

/// How a chat row is inked, the same on three desks.
///
/// A list of two thousand chats is scanned, not read, and what is scanned for is the handful that
/// want something. So the ink is spent in that order: weight for the rows that are waiting or
/// unread, full strength for the ones that are busy, and one step back for everything that is
/// settled and has been seen. The figures are here rather than in each client because a list that
/// dims by 66% on one desk and 80% on another is two lists.
public enum ChatRowInk {
    public enum Emphasis: Hashable, Sendable {
        /// Waiting on the person, or unread: the heavier face at full strength.
        case strong
        /// Busy, failed or away: the regular face at full strength.
        case plain
        /// Settled and read: the regular face, one step back.
        case receded
    }

    public enum ColumnMark: Equatable, Sendable {
        case activity(ActivityKind)
        case unread
        case none
    }

    public enum TitleMark: Hashable, Sendable {
        case pinned
        case saved
        case scheduled
        /// A pull request the chat opened is open, drawn in its ``PullRequestFace``.
        case pullRequest

        /// The SF Symbol an Apple client draws. A pull request's own comes from its face.
        public var symbol: String {
            switch self {
            case .pinned: return "pin.fill"
            case .saved: return "bookmark.fill"
            case .scheduled: return "clock"
            case .pullRequest: return PullRequestFace.Tone.open.symbol
            }
        }

        /// The one-column glyph a text client draws.
        public var glyph: String {
            switch self {
            case .pinned: return "⌃"
            case .saved: return "◆"
            case .scheduled: return "◷"
            case .pullRequest: return "⇡"
            }
        }

        public var spoken: String {
            switch self {
            case .pinned: return Localized.text("Pinned")
            case .saved: return Localized.text("Saved")
            case .scheduled: return Localized.text("A schedule asks in this conversation")
            case .pullRequest: return Localized.text("Pull request open")
            }
        }
    }

    /// How hard a row's title is pressed. A row waiting on the person and a settled row they have
    /// not read are the two that are looked for, so they share the heaviest ink. A turn in flight
    /// is full strength without the weight, read or not: its clock moves with every token, so it
    /// is unread for as long as it runs, and weighting it would weight the whole section. A row
    /// that failed or lost its machine is the same once seen, and a settled row that has been read
    /// steps back, because it is most of the list and none of the news.
    public static func emphasis(state: SessionRowState, unread: Bool) -> Emphasis {
        if state.needsYou { return .strong }
        if state.isInFlight { return .plain }
        if unread { return .strong }
        return state.activity == nil ? .receded : .plain
    }

    /// The title's face on each rung: bold for a row that is looked for, regular for every other.
    public static func titleRole(_ emphasis: Emphasis) -> TypeRole {
        emphasis == .strong ? .rowTitleUnread : .rowTitle
    }

    /// A read row's title against the label colour. At 84% a list of read rows looked unread, with
    /// nothing beside it to compare against, so read has to look read by itself.
    public static let recededTitle = 0.66
    /// A read row's model chip against its own hues, so the rainbow on a row nobody needs to look
    /// at is never the brightest thing in the list.
    public static let recededChip = 0.55
    /// A read row's project and its worked time against their own ink, so its last line sits under
    /// its title and never beside it.
    public static let recededFacts = 0.72
    /// The quoted answer on an unread row, a step under its title.
    public static let quotedNews = 0.82

    public static func titleOpacity(_ emphasis: Emphasis) -> Double {
        emphasis == .receded ? recededTitle : 1
    }

    public static func chipOpacity(_ emphasis: Emphasis) -> Double {
        emphasis == .receded ? recededChip : 1
    }

    public static func factsOpacity(_ emphasis: Emphasis) -> Double {
        emphasis == .receded ? recededFacts : 1
    }

    /// How many lines the news may take. A quoted answer is the payload and a question is the
    /// decision, so each gets two; everything else is a status rewritten while the turn runs and
    /// keeps to one, so a step that changes never changes the height of its row. One line and Two
    /// lines keep every voice to one; Roomy gives the quote five and the question three. At the
    /// largest type sizes a line holds a few words, so the quote may take four and the question two
    /// whatever the preset.
    public static func newsLines(
        _ voice: ChatRowNews.Voice, preset: ChatRowPreset = .standard, largeType: Bool = false
    ) -> Int {
        if largeType {
            switch voice {
            case .said: return 4
            case .asking: return 2
            case .working, .failed, .away: return 1
            }
        }
        switch (preset, voice) {
        case (.standard, .said), (.standard, .asking): return 2
        case (.roomy, .said): return 5
        case (.roomy, .asking): return 3
        default: return 1
        }
    }
}
