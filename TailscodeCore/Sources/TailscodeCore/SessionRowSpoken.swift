import Foundation

/// What a screen reader is told about one chat row, the same sentence on every client: the title,
/// the state and the news, whether it is unread, its marks and the master that runs it, then where
/// it is, who runs it, how long it was worked in and when it last moved.
///
/// Every fact the row's preset and the list's vocabulary let it say is said, whatever the list's
/// width drew: a fact a narrow sidebar dropped is still a fact about the chat. The marks are all of
/// the row's, not only those its heading leaves it, because a reader moving row by row may never
/// hear the heading. The facts are held and put into words only when asked, because the relative
/// date is an ICU call and a row is dressed far more often than it is read aloud.
public struct SessionRowSpoken: Hashable, Sendable {
    public var title: String
    public var state: String?
    public var news: String?
    public var unread: Bool
    public var marks: [ChatRowInk.TitleMark]
    /// Where the pull request the chat is in review for stands, said in place of its bare mark.
    public var pullRequest: String?
    public var master: String?
    public var project: String?
    public var server: String?
    public var agent: String?
    public var model: String?
    /// "worked 1 hour 5 minutes" (``SessionRowTime/spoken``).
    public var worked: String?
    public var updatedAt: Date

    public init(
        title: String, state: String? = nil, news: String? = nil, unread: Bool = false,
        marks: [ChatRowInk.TitleMark] = [], master: String? = nil, project: String? = nil,
        server: String? = nil, agent: String? = nil, model: String? = nil, updatedAt: Date,
        pullRequest: String? = nil, worked: String? = nil
    ) {
        self.title = title
        self.state = state
        self.news = news
        self.unread = unread
        self.marks = marks
        self.pullRequest = pullRequest
        self.master = master
        self.project = project
        self.server = server
        self.agent = agent
        self.model = model
        self.worked = worked
        self.updatedAt = updatedAt
    }

    /// A chat as its row says it.
    ///
    /// - Parameter plan: the facts the preset and the vocabulary let the row say, before any width.
    /// - Parameter master: the name of the master the chat is a task of, when the row wears its mark.
    /// - Parameter title: the title as the client draws it, when that differs from the listing's.
    public init(row: SessionRowModel, plan: SessionRowPlan, master: String?, title: String? = nil) {
        self.init(
            title: title ?? row.title, state: row.state.activity?.spoken, news: plan.news?.spoken,
            unread: row.unread, marks: row.titleMarks(under: nil), master: plan.master ? master : nil,
            project: plan.project == nil ? nil : row.entry.session.projectSpoken, server: plan.server,
            agent: plan.agent == nil ? nil : row.backendName,
            model: plan.chip == nil ? nil : plan.chipSpoken,
            updatedAt: row.entry.session.updatedAt, pullRequest: plan.pullRequest?.spoken,
            worked: row.time.spoken)
    }

    /// The sentence, its facts in the order the row draws them, the times last.
    public func sentence(now: Date = Date()) -> String {
        var parts = [title]
        if let state { parts.append(state) }
        if let news, news != state { parts.append(news) }
        if unread { parts.append(Localized.text("Unread")) }
        parts.append(contentsOf: marks.map { $0 == .pullRequest ? pullRequest ?? $0.spoken : $0.spoken })
        if let master { parts.append(Localized.text("A task of %@", master)) }
        parts.append(contentsOf: [project, server, agent, model, worked].compactMap { $0 })
        parts.append(Self.when(updatedAt, now: now))
        return parts.joined(separator: ", ")
    }

    /// How long ago `date` was, as words in the person's language ("10 minutes ago", "yesterday").
    /// The row's "10m" is for an eye; read aloud it is a letter. Foundation's relative style
    /// always measures from the clock, so the distance from `now` is carried over to it.
    public static func when(_ date: Date, now: Date = Date()) -> String {
        relative.format(Date().addingTimeInterval(date.timeIntervalSince(now)))
    }

    private static let relative = Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide)
}
