import Foundation

/// What one row says under the list's preset, before the width it is drawn at is known, and every
/// shorter way of saying it.
///
/// A narrow list loses whole facts rather than the ends of words, in one order on every client:
/// the master's mark, the bookmark, the schedule, then when it last moved, the effort, the model,
/// the agent and the machine, and only then is the project cut — and dropped whole once there is no
/// room for more than a few letters of it. The time in the column never goes, and the
/// pin never does. The plan is decided where the news is
/// (``eligible(_:preset:vocabulary:section:news:chip:)``) and fitted on each layout pass
/// (``fitted(contentWidth:largeType:measure:)``); it never rides on the cached row model, because a
/// width is not a fact about a conversation.
public struct SessionRowPlan: Hashable, Sendable {
    public let preset: ChatRowPreset
    /// The marks after the title the row may wear, in the order they are drawn.
    public let marks: [ChatRowInk.TitleMark]
    /// How the pull request mark is drawn, when the row wears one.
    public let pullRequest: PullRequestFace?
    /// Whether the row wears its master's mark, a task one of the person's masters runs.
    public let master: Bool
    public let news: ChatRowNews?
    public let project: String?
    /// What is drawn before the project's name, wherever the name is.
    public let projectMark: ProjectMark?
    public let server: String?
    public let agent: String?
    /// The model, nil when the listing's vocabulary already says it or the preset leaves it out.
    public let chip: ModelChip?
    /// The model's full name before the row drops a brand its agent already wears.
    public let chipSpoken: String?
    /// When a chat at rest last moved (``SessionRowModel/moved``).
    public let moved: String?
    /// What the column at the row's end says (``SessionRowModel/figure``).
    public let figure: String

    /// The narrowest a title is let get before the marks after it give way.
    public static let titleFloor: Double = 90
    /// The room between a title and the project that stands after it.
    public static let besideGap: Double = 8

    /// The facts a row gives up as its list narrows, in the order it gives them up.
    public enum Fact: CaseIterable, Hashable, Sendable {
        case master
        case saved
        case scheduled
        case moved
        case effort
        case chip
        case agent
        case machine
    }

    public init(
        preset: ChatRowPreset, marks: [ChatRowInk.TitleMark], master: Bool, news: ChatRowNews?,
        project: String?, server: String?, agent: String?, chip: ModelChip?,
        chipSpoken: String? = nil, moved: String? = nil, figure: String, pullRequest: PullRequestFace? = nil,
        projectMark: ProjectMark? = nil
    ) {
        self.preset = preset
        self.marks = marks
        self.pullRequest = pullRequest
        self.master = master
        self.news = news
        self.project = project
        self.projectMark = project == nil ? nil : projectMark
        self.server = server
        self.agent = agent
        self.chip = chip
        self.chipSpoken = chipSpoken ?? chip?.name
        self.moved = moved
        self.figure = figure
    }

    /// A look with the time on the title's line has room for one, so a chat at rest says when it last
    /// moved there and one at work how long it has been at it.
    ///
    /// - Parameter chip: the model as this device reads it (`ModelBadge.chip(for:)`), left unsaid
    ///   when the listing runs it on most rows.
    public static func eligible(
        _ row: SessionRowModel, preset: ChatRowPreset, vocabulary: ChatListVocabulary,
        section: SessionSection?, news: ChatRowNews?, chip: ModelChip?
    ) -> SessionRowPlan {
        let facets = row.facets(vocabulary)
        let brief = preset.shape.figureLeads
        let server = brief && facets.project == nil && facets.server == nil ? row.serverName : facets.server
        let fullChip = brief || !vocabulary.namesModel(of: row) ? nil : chip
        let agent = brief ? nil : facets.agent
        return SessionRowPlan(
            preset: preset, marks: row.titleMarks(under: section),
            master: !brief && row.entry.session.expertID?.isEmpty == false, news: preset.keeps(news),
            project: facets.project, server: server, agent: agent,
            chip: fullChip.map { rowChip($0, agent: agent) }, chipSpoken: fullChip?.name,
            moved: brief ? nil : facets.moved, figure: brief ? facets.moved ?? facets.figure : facets.figure,
            pullRequest: PullRequestFace(row.entry.session), projectMark: row.projectMark)
    }

    /// A row never prints the brand twice across its two weights: an agent called DeepSeek beside
    /// its own DeepSeek-V4.1-Flash leaves the model as V4.1-Flash. The full name is kept for the
    /// row's spoken sentence.
    static func rowChip(_ chip: ModelChip, agent: String?) -> ModelChip {
        guard let agent, !agent.isEmpty,
            let brand = agent.split(separator: " ").first.map(String.init), brand.count >= 3,
            chip.name.count > brand.count + 1,
            String(chip.name.prefix(brand.count)).caseInsensitiveCompare(brand) == .orderedSame
        else { return chip }
        let rest = chip.name.dropFirst(brand.count)
        guard let separator = rest.first, separator == "-" || separator == " " || separator == "·" || separator == ":" else {
            return chip
        }
        let trimmed = rest.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return chip }
        return ModelChip(name: trimmed, family: chip.family, effort: chip.effort)
    }

    /// The title line at one length: the marks still worn after the title.
    public struct Title: Hashable, Sendable {
        public let marks: [ChatRowInk.TitleMark]
        public let master: Bool
    }

    /// The last line at one length, the column at its end apart.
    public struct Meta: Hashable, Sendable {
        public let project: String?
        public let server: String?
        public let agent: String?
        public let chip: ModelChip?
        public let saysEffort: Bool
        public var moved: String? = nil

        /// Which machine and which agent as one run of words.
        public var origin: String? {
            SessionRowFacets(project: nil, server: server, agent: agent, figure: "").origin
        }
    }

    /// Every length the title line can be said in, longest first. The pin is never given up.
    public var titleLadder: [Title] {
        var marks = self.marks
        var master = self.master
        var ladder = [Title(marks: marks, master: master)]
        if master {
            master = false
            ladder.append(Title(marks: marks, master: master))
        }
        for drop in [ChatRowInk.TitleMark.saved, .scheduled] where marks.contains(drop) {
            marks.removeAll { $0 == drop }
            ladder.append(Title(marks: marks, master: master))
        }
        return ladder
    }

    /// Every length the last line can be said in, longest first, ending on the project alone (or
    /// the machine, for a chat in no project), which a line too short for it cuts.
    public var metaLadder: [Meta] {
        var ladder: [Meta] = []
        var meta = Meta(
            project: project, server: server, agent: agent, chip: chip, saysEffort: chip?.effort != nil,
            moved: moved)
        ladder.append(meta)
        if meta.moved != nil {
            meta.moved = nil
            ladder.append(meta)
        }
        if meta.saysEffort {
            meta = Meta(project: project, server: server, agent: agent, chip: chip, saysEffort: false)
            ladder.append(meta)
        }
        if meta.chip != nil {
            meta = Meta(project: project, server: server, agent: agent, chip: nil, saysEffort: false)
            ladder.append(meta)
        }
        if meta.agent != nil, meta.project != nil || meta.server != nil {
            meta = Meta(project: project, server: server, agent: nil, chip: nil, saysEffort: false)
            ladder.append(meta)
        }
        if meta.server != nil, meta.project != nil {
            meta = Meta(project: project, server: nil, agent: nil, chip: nil, saysEffort: false)
            ladder.append(meta)
        }
        return ladder
    }

    /// The last line with nothing but its column left on it.
    static let bare = Meta(project: nil, server: nil, agent: nil, chip: nil, saysEffort: false)

    /// What a client measures to fit a row: each in the points it would draw.
    public struct Measure {
        /// The title's own width on one line.
        public var title: Double
        /// The width the marks after the title take, the gap before them included.
        public var marks: (Title) -> Double
        /// The width of the last line's left-hand words.
        public var meta: (Meta) -> Double
        /// The width of the column at the row's end, the gap before it included.
        public var figure: Double
        /// The least room a project is cut into rather than dropped: a few letters and the
        /// ellipsis.
        public var projectFloor: Double

        public init(
            title: Double, marks: @escaping (Title) -> Double, meta: @escaping (Meta) -> Double,
            figure: Double, projectFloor: Double
        ) {
            self.title = title
            self.marks = marks
            self.meta = meta
            self.figure = figure
            self.projectFloor = projectFloor
        }
    }

    /// The row as it is drawn at one width.
    public struct Fitted: Hashable, Sendable {
        public let title: Title
        public let meta: Meta
        /// At the largest sizes the figure is said in the last line's words rather than in a column.
        public let figureInline: Bool
        /// How many lines the news may take.
        public let newsLines: Int
        /// Whether the last line is drawn at all.
        public var drawsMeta = true
        /// Whether the project stands after the title, on a row with no line of its own for it.
        public var projectBeside = false
    }

    /// The project alone, as it stands after a title.
    public var beside: Meta? {
        project.map { Meta(project: $0, server: nil, agent: nil, chip: nil, saysEffort: false) }
    }

    /// The longest saying of each line that fits. At the largest type every line wraps, so the
    /// chrome — the model and its effort — goes first and the figure joins the words of the last
    /// line instead of holding a column it would crowd.
    public func fitted(contentWidth: Double, largeType: Bool, measure: Measure) -> Fitted {
        let lines = news.map { ChatRowInk.newsLines($0.voice, preset: preset, largeType: largeType) } ?? 0
        if largeType {
            return Fitted(
                title: titleLadder[0],
                meta: Meta(project: project, server: server, agent: agent, chip: nil, saysEffort: false, moved: moved),
                figureInline: true, newsLines: lines)
        }
        let shape = preset.shape
        let titleRoom = min(measure.title, Self.titleFloor)
        let titleWidth = contentWidth - (shape.figureLeads ? measure.figure : 0)
        let ladder = titleLadder
        let title =
            ladder.first { titleWidth - measure.marks($0) >= titleRoom } ?? ladder[ladder.count - 1]
        guard shape.drawsPlace(news: news != nil) else {
            let left = titleWidth - measure.title - measure.marks(title)
            let isBeside = shape.place == .besideTitle && beside.map { measure.meta($0) + Self.besideGap <= left } == true
            return Fitted(
                title: title, meta: isBeside ? beside ?? Self.bare : Self.bare, figureInline: false, newsLines: lines,
                drawsMeta: false, projectBeside: isBeside)
        }
        let room = contentWidth - (shape.figureLeads ? 0 : measure.figure)
        let metas = metaLadder
        if let fit = metas.first(where: { measure.meta($0) <= room }) {
            return Fitted(title: title, meta: fit, figureInline: false, newsLines: lines)
        }
        let shortest = metas.last ?? Self.bare
        let meta = room < measure.projectFloor ? Self.bare : shortest
        return Fitted(title: title, meta: meta, figureInline: false, newsLines: lines)
    }
}
