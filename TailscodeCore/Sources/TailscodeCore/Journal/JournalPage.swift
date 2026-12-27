import CodingAgentKit
import Foundation

/// One page of the Journal as the app counted it, before anybody writes a word: which chats moved,
/// what they changed, and when. Every number and every name on the page comes from here. The model
/// that writes the sentences is never asked how many, how long or whether.
public struct JournalPage: Sendable, Equatable {
    /// One commit.
    public struct Change: Sendable, Hashable, Identifiable {
        public let hash: String
        public let subject: String
        public let at: Date
        public let project: String
        /// Nil where the repository has no remote to send it to.
        public let pushed: Bool?
        public let release: String?

        public var id: String { hash }

        public init(
            hash: String, subject: String, at: Date, project: String, pushed: Bool?, release: String?
        ) {
            self.hash = hash
            self.subject = subject
            self.at = at
            self.project = project
            self.pushed = pushed
            self.release = release
        }
    }

    public enum Standing: Sendable, Hashable {
        case done
        case working
        /// It stopped to ask, in the words it asked.
        case waiting(String)
    }

    /// One chat's part in the page.
    public struct Piece: Sendable, Equatable, Identifiable {
        public let profileID: String
        public let sessionID: String
        public let machine: String
        public let title: String
        /// Where most of its changes went; nil for a chat that changed nothing.
        public let project: String?
        public let alsoIn: [String]
        /// Oldest first.
        public let changes: [Change]
        public let files: Int
        public let first: Date
        public let last: Date
        public let model: String?
        public let agent: String?
        public var standing: Standing
        /// What was asked and how the answer began, for a chat with no change to tell it by.
        public var question: String?
        public var answer: String?

        public var id: String { profileID + "/" + sessionID }
        /// Changes that are on their machine alone.
        public var unsent: Int { changes.count { $0.pushed == false } }
        /// What the piece's line is written from, as one number, so a line is kept while that is
        /// the same: its changes, or for a chat with none the second it last moved.
        public var weight: Int { changes.isEmpty ? Int(last.timeIntervalSinceReferenceDate) : changes.count }

        public init(
            profileID: String, sessionID: String, machine: String, title: String, project: String?,
            alsoIn: [String] = [], changes: [Change] = [], files: Int = 0, first: Date, last: Date,
            model: String? = nil, agent: String? = nil, standing: Standing = .done,
            question: String? = nil, answer: String? = nil
        ) {
            self.profileID = profileID
            self.sessionID = sessionID
            self.machine = machine
            self.title = title
            self.project = project
            self.alsoIn = alsoIn
            self.changes = changes
            self.files = files
            self.first = first
            self.last = last
            self.model = model
            self.agent = agent
            self.standing = standing
            self.question = question
            self.answer = answer
        }
    }

    /// A project and the chats that did most of their work in it, the largest first.
    public struct Chapter: Sendable, Equatable, Identifiable {
        public let name: String
        /// Every change in the project, whichever chat made it.
        public let changes: Int
        public var pieces: [Piece]

        public var id: String { name }

        public init(name: String, changes: Int, pieces: [Piece]) {
            self.name = name
            self.changes = changes
            self.pieces = pieces
        }
    }

    public struct Hour: Sendable, Equatable {
        public var changes: Int
        public var turns: Int
        public var projects: [String]

        public init(changes: Int = 0, turns: Int = 0, projects: [String] = []) {
            self.changes = changes
            self.turns = turns
            self.projects = projects
        }

        public var isEmpty: Bool { changes == 0 && turns == 0 }
    }

    /// What the servers' own ledgers say of the span, which arrives after the rest.
    public struct Figures: Sendable, Equatable {
        public var turns: Int
        public var tools: Int
        public var estimateUSD: Double

        public init(turns: Int = 0, tools: Int = 0, estimateUSD: Double = 0) {
            self.turns = turns
            self.tools = tools
            self.estimateUSD = estimateUSD
        }
    }

    /// One day of a week.
    public struct Day: Sendable, Equatable, Identifiable {
        public let day: ChatDay
        public let changes: Int
        public let chats: Int
        /// The chat that changed the most that day.
        public let lead: String?
        /// What that day's own page is headed, once it has been written.
        public var headline: String?
        public let isAhead: Bool

        public var id: String { day.key }

        public init(
            day: ChatDay, changes: Int, chats: Int, lead: String?, headline: String? = nil, isAhead: Bool
        ) {
            self.day = day
            self.changes = changes
            self.chats = chats
            self.lead = lead
            self.headline = headline
            self.isAhead = isAhead
        }
    }

    public let span: JournalSpan
    public var chapters: [Chapter]
    /// Chats that moved and changed nothing: questions, reading, plans.
    public var talks: [Piece]
    /// An hour each, 24 for a day and 168 for a week.
    public var hours: [Hour]
    public var days: [Day]
    public var figures: Figures?
    public let files: Int
    /// How much of the span has been lived, 0 to 1; nil once all of it has.
    public let lived: Double?
    /// Machines that did not answer, by name.
    public let missing: [String]
    /// The servers hold more changes than they answered with, so the page may be counted short.
    public let isShort: Bool
    /// The last day before a quiet span on which anything happened.
    public var lastMoved: ChatDay?

    public init(
        span: JournalSpan, chapters: [Chapter], talks: [Piece], hours: [Hour], days: [Day] = [],
        figures: Figures? = nil, files: Int = 0, lived: Double? = nil, missing: [String] = [],
        isShort: Bool = false
    ) {
        self.span = span
        self.chapters = chapters
        self.talks = talks
        self.hours = hours
        self.days = days
        self.figures = figures
        self.files = files
        self.lived = lived
        self.missing = missing
        self.isShort = isShort
    }

    public var changes: Int { chapters.reduce(0) { $0 + $1.changes } }
    public var chats: Int { chapters.reduce(talks.count) { $0 + $1.pieces.count } }
    public var isQuiet: Bool { chapters.isEmpty && talks.isEmpty }
    public var isLive: Bool { lived != nil }

    /// Every piece in the order the page is read: by project, then the talks.
    public var pieces: [Piece] { chapters.flatMap(\.pieces) + talks }

    public func piece(_ id: String) -> Piece? { pieces.first { $0.id == id } }

    /// The pieces that changed something, the largest first, whichever project they are in.
    public var ranked: [Piece] {
        chapters.flatMap(\.pieces).sorted { Self.outranks($0, $1) }
    }

    /// The chats that stopped to ask, the longest wait first.
    public var waiting: [Piece] {
        pieces.filter { if case .waiting = $0.standing { true } else { false } }.sorted { $0.last < $1.last }
    }

    public var unsent: Int { chapters.reduce(0) { $0 + $1.pieces.reduce(0) { $0 + $1.unsent } } }

    /// The versions that went out with something made in the span, newest first.
    public var releases: [String] {
        var seen = Set<String>()
        return chapters.flatMap(\.pieces).flatMap(\.changes).sorted { $0.at > $1.at }.compactMap(\.release)
            .filter { seen.insert($0).inserted }
    }

    static func outranks(_ lhs: Piece, _ rhs: Piece) -> Bool {
        if lhs.changes.count != rhs.changes.count { return lhs.changes.count > rhs.changes.count }
        if lhs.files != rhs.files { return lhs.files > rhs.files }
        if lhs.last != rhs.last { return lhs.last > rhs.last }
        return lhs.id < rhs.id
    }
}
