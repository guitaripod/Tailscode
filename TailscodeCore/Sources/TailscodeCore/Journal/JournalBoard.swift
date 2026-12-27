import Foundation

/// The Journal's page laid out: what stands on it from top to bottom, in which words, and which of
/// them are still being written. The same on every client, so each only decides how a row looks.
public struct JournalBoard: Sendable, Equatable {
    /// Words with the state they are in.
    public enum Words: Sendable, Equatable {
        /// Nothing yet; the room for them is kept.
        case awaited
        /// The model is on them.
        case writing(String)
        case settled(String)
        /// What the app says until the model has said it better.
        case standIn(String)

        public var text: String {
            switch self {
            case .awaited: ""
            case .writing(let text), .settled(let text), .standIn(let text): text
            }
        }

        public var isWriting: Bool { if case .writing = self { true } else { false } }
    }

    public struct Row: Sendable, Equatable, Identifiable {
        public let id: String
        public let title: String
        public let words: Words
        public let kind: JournalKind?
        public let detail: String
        public let isWorking: Bool
        /// Whether its words are what it stopped to ask.
        public let isAsking: Bool
        public let unsent: Int
        public let changes: [JournalPage.Change]
        public let model: String?
        public let agent: String?
        public let profileID: String
        public let sessionID: String
        public let last: Date

        /// The whole row, for whoever hears it.
        public var spoken: String {
            [isAsking ? JournalWords.waiting : kind?.title, words.text, title == words.text ? nil : title, detail]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    public struct Chapter: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let detail: String
        /// Its part of everything that changed, 0 to 1.
        public let share: Double
        public let rows: [Row]
        /// How many more there are under "%d more".
        public let hidden: Int
        public let isOpen: Bool

        /// The whole project in a line, for whoever hears it.
        public var spoken: String { name + ", " + detail }
    }

    public struct Figure: Sendable, Equatable {
        public let value: String
        public let name: String
    }

    public struct Day: Sendable, Equatable, Identifiable {
        public let id: String
        public let span: JournalSpan
        public let weekday: String
        public let date: String
        /// What the day was about: its own headline, or the chat that changed the most.
        public let words: String
        public let isWritten: Bool
        public let detail: String
        /// Its height beside the week's busiest day, 0 to 1.
        public let level: Double
    }

    /// A line that explains itself, with something to press where that helps.
    public struct Notice: Sendable, Equatable {
        public enum Act: Sendable, Equatable {
            case openSettings, retry, addServer
            case turn(JournalSpan)
        }

        public let symbol: String
        public let text: String
        public let act: Act?
        /// Whether the writing will go on by itself.
        public let isWait: Bool

        public var button: String? {
            switch act {
            case .openSettings: JournalWords.turnOn
            case .retry: JournalWords.retry
            case .addServer: JournalWords.addServer
            case .turn(let span): JournalWords.name(span)
            case nil: nil
            }
        }
    }

    public enum Block: Sendable, Equatable, Identifiable {
        case names([String])
        case notice(Notice)
        case figures([Figure])
        case days([Day])
        case waiting([Row], hidden: Int, isOpen: Bool)
        case chapter(Chapter)
        /// The projects with the least in them, a line each: a press opens one as a chapter.
        case projects([Chapter], hidden: Int, isOpen: Bool)
        case talks([Row], hidden: Int, isOpen: Bool)
        case foot([String])
        /// Room for what is still being counted.
        case awaited

        public var id: String {
            switch self {
            case .names: "names"
            case .notice: "notice"
            case .figures: "figures"
            case .days: "days"
            case .waiting: "waiting"
            case .chapter(let chapter): "chapter/" + chapter.id
            case .projects: "projects"
            case .talks: "talks"
            case .foot: "foot"
            case .awaited: "awaited"
            }
        }
    }

    public static let rowsShown = 4
    /// How many projects are told chat by chat. The rest are a line each, so a page of a dozen
    /// projects is still read to its end.
    static let chaptersShown = 5
    /// A page of seven days has a day's worth of rows and no more: each of its days has a page.
    static let weekRowsShown = 3
    static let weekChaptersShown = 4
    /// The most of a question that is shown: the chat has the rest.
    static let questionShown = 150
    /// What "%d more" under each block that is no chapter opens.
    public static let talks = "talks/", waiting = "waiting/", projects = "projects/"

    public let span: JournalSpan
    public let date: String
    public let headline: Words
    /// Nil where the page has no such sentence and will not get one.
    public let lede: Words?
    public let blocks: [Block]
    /// Whether the page as a whole is being written.
    public let isWriting: Bool
    /// Whether there is anything to send on or write again.
    public let canShare: Bool
    public let canRewrite: Bool

    /// - Parameters:
    ///   - open: the chapters whose every row is shown.
    ///   - device: what this device is called in a sentence, "this iPhone".
    public init(
        _ reading: JournalReading, open: Set<String> = [], device: String, now: Date = Date(),
        calendar: Calendar = .journal
    ) {
        let page = reading.page
        let telling = reading.telling
        span = reading.span
        date = JournalWords.date(reading.span, now: now, calendar: calendar)
        isWriting = reading.phase == .writing
        let pen = Pen(reading)
        if let empty = JournalWords.empty(reading) {
            headline = .settled(empty.title)
            lede = .settled(empty.detail)
            blocks = Self.empty(reading, now: now, calendar: calendar)
            canShare = false
            canRewrite = false
            return
        }
        headline = pen.words(.headline, telling?.headline, standIn: page.map(JournalWords.heading))
        if telling?.lede != nil || pen.mayCome(.lede) {
            let lede = pen.words(.lede, telling?.lede, standIn: nil)
            self.lede = reading.phase == .gathering || !lede.text.isEmpty || pen.mayCome(.lede) ? lede : nil
        } else {
            lede = nil
        }
        guard let page else {
            blocks = [.awaited]
            canShare = false
            canRewrite = false
            return
        }
        canShare = true
        canRewrite = reading.phase == .written && telling?.isEmpty == false
        var blocks: [Block] = []
        if let names = telling?.names, !names.isEmpty { blocks.append(.names(names)) }
        if let notice = Self.notice(reading, device: device) { blocks.append(.notice(notice)) }
        let figures = JournalWords.figures(page).map { Figure(value: $0.value, name: $0.name) }
        if !figures.isEmpty { blocks.append(.figures(figures)) }
        if !page.days.isEmpty { blocks.append(.days(Self.days(page, calendar))) }
        let rows = { (piece: JournalPage.Piece) in pen.row(piece) }
        let most = Self.told(page).rows
        let waiting = Self.fold(page.waiting, most, isOpen: open.contains(Self.waiting))
        if !waiting.shown.isEmpty {
            blocks.append(.waiting(waiting.shown.map(pen.asking), hidden: waiting.hidden, isOpen: waiting.isOpen))
        }
        blocks += Self.projects(page, open: open, rows: rows)
        let talks = Self.fold(page.talks, most, isOpen: open.contains(Self.talks))
        if !talks.shown.isEmpty { blocks.append(.talks(talks.shown.map(rows), hidden: talks.hidden, isOpen: talks.isOpen)) }
        var foot = JournalWords.caveats(page)
        if let telling, !telling.isEmpty, reading.isSettled { foot.append(JournalWords.signature(telling)) }
        if !foot.isEmpty { blocks.append(.foot(foot)) }
        self.blocks = blocks
    }

    /// How many of a page's projects are told chat by chat, and how many chats of each: a project
    /// is only put away with others where that makes the page shorter.
    static func told(_ page: JournalPage) -> (chapters: Int, rows: Int) {
        let whole = page.span.isWeek ? weekChaptersShown : chaptersShown
        return (page.chapters.count > whole + 1 ? whole : page.chapters.count, page.span.isWeek ? weekRowsShown : rowsShown)
    }

    /// The first of a list, or all of it once it is open. One row is never hidden behind a line
    /// that takes its room, and a list with nothing to hide has nothing to close.
    private static func fold<Item>(_ items: [Item], _ most: Int, isOpen: Bool) -> (shown: [Item], hidden: Int, isOpen: Bool) {
        guard items.count > most + 1 else { return (items, 0, false) }
        return isOpen ? (items, 0, true) : (Array(items.prefix(most)), items.count - most, false)
    }

    /// The projects with the most in them chat by chat, with any other that was opened, and then
    /// the rest in one card.
    private static func projects(
        _ page: JournalPage, open: Set<String>, rows: (JournalPage.Piece) -> Row
    ) -> [Block] {
        let (top, rowsShown) = told(page)
        let most = Double(max(page.changes, 1))
        func chapter(_ chapter: JournalPage.Chapter, _ told: (shown: [JournalPage.Piece], hidden: Int, isOpen: Bool)) -> Chapter {
            Chapter(
                id: chapter.id, name: chapter.name,
                detail: JournalWords.changes(chapter.changes) + " · " + JournalWords.chats(chapter.pieces.count),
                share: Double(chapter.changes) / most, rows: told.shown.map(rows), hidden: told.hidden, isOpen: told.isOpen)
        }
        var blocks = page.chapters.prefix(top).map { Block.chapter(chapter($0, fold($0.pieces, rowsShown, isOpen: open.contains($0.id)))) }
        let rest = page.chapters.dropFirst(top)
        blocks += rest.filter { open.contains($0.id) }.map { .chapter(chapter($0, ($0.pieces, 0, true))) }
        let lines = fold(rest.filter { !open.contains($0.id) }, rowsShown + 1, isOpen: open.contains(projects))
        guard !lines.shown.isEmpty else { return blocks }
        return blocks + [.projects(lines.shown.map { chapter($0, ([], 0, false)) }, hidden: lines.hidden, isOpen: lines.isOpen)]
    }

    private static func empty(_ reading: JournalReading, now: Date, calendar: Calendar) -> [Block] {
        switch reading.phase {
        case .unreachable: [.notice(Notice(symbol: "wifi.exclamationmark", text: "", act: .retry, isWait: false))]
        case .noServers: [.notice(Notice(symbol: "desktopcomputer", text: "", act: .addServer, isWait: false))]
        case .quiet:
            reading.page?.lastMoved.map { day in
                let there: JournalSpan = reading.span.isWeek ? .week(of: day, now: now, calendar: calendar) : .day(day)
                return [.notice(Notice(symbol: "clock.arrow.circlepath", text: "", act: .turn(there), isWait: false))]
            } ?? []
        default: []
        }
    }

    private static func notice(_ reading: JournalReading, device: String) -> Notice? {
        guard case .plain(let silence) = reading.phase,
            let text = JournalWords.silence(silence, device: device, hasWords: reading.telling?.isEmpty == false)
        else { return nil }
        switch silence {
        case .off: return Notice(symbol: "apple.intelligence", text: text, act: .openSettings, isWait: false)
        case .fetching: return Notice(symbol: "arrow.down.circle", text: text, act: nil, isWait: true)
        case .hot: return Notice(symbol: "thermometer.medium", text: text, act: nil, isWait: true)
        case .lowPower: return Notice(symbol: "battery.25percent", text: text, act: nil, isWait: true)
        case .heldBack, .failed: return Notice(symbol: "arrow.clockwise", text: text, act: .retry, isWait: false)
        case .missing, .foreign: return Notice(symbol: "number", text: text, act: nil, isWait: false)
        case .behind, .muted: return nil
        }
    }

    private static func days(_ page: JournalPage, _ calendar: Calendar) -> [Day] {
        let most = Double(max(page.days.map(\.changes).max() ?? 0, 1))
        return page.days.reversed().filter { !$0.isAhead }.map { day in
            let words = day.headline ?? day.lead ?? JournalWords.quiet(.day(day.day))
            return Day(
                id: day.id, span: .day(day.day), weekday: JournalWords.weekday(day.day, calendar: calendar),
                date: calendar.component(.day, from: day.day.start(in: calendar)).formatted(), words: words,
                isWritten: day.headline != nil,
                detail: day.changes > 0 ? JournalWords.changes(day.changes) : day.chats > 0 ? JournalWords.chats(day.chats) : "",
                level: Double(day.changes) / most)
        }
    }

    /// Which words are the model's to write and how far it has come.
    private struct Pen {
        let reading: JournalReading
        private let asked: Set<String>
        private let hasSeconds: Bool

        init(_ reading: JournalReading) {
            self.reading = reading
            let plan = reading.phase == .writing ? reading.page.map(JournalPlan.init) : nil
            asked = Set(plan?.pieces.filter(JournalPlan.isAsked).map(\.id) ?? [])
            hasSeconds = (plan?.seconds.count ?? 0) > 1
        }

        /// Whether the model has yet to write a part.
        func mayCome(_ part: JournalAsk.Part) -> Bool {
            switch reading.phase {
            case .gathering: return reading.page == nil
            case .writing:
                if case .piece(let id) = part { return asked.contains(id) }
                return part != .lede || hasSeconds
            default: return false
            }
        }

        func words(_ part: JournalAsk.Part, _ text: String?, standIn: String?) -> Words {
            if let text, !text.isEmpty { return reading.pen == part ? .writing(text) : .settled(text) }
            if mayCome(part) {
                if case .piece = part, let standIn { return .standIn(standIn) }
                return .awaited
            }
            return .settled(standIn ?? "")
        }

        /// A chat that waits, told by what it asked.
        func asking(_ piece: JournalPage.Piece) -> Row {
            let row = row(piece)
            var asks = piece.title
            if case .waiting(let question) = piece.standing, !question.isEmpty { asks = JournalText.clip(question, JournalBoard.questionShown) }
            return Row(
                id: row.id, title: row.title, words: .settled(asks), kind: nil, detail: row.detail, isWorking: false,
                isAsking: true, unsent: 0, changes: [], model: row.model, agent: row.agent, profileID: row.profileID,
                sessionID: row.sessionID, last: row.last)
        }

        func row(_ piece: JournalPage.Piece) -> Row {
            let line = reading.telling?.lines[piece.id]
            let own = JournalWords.line(piece)
            return Row(
                id: piece.id, title: piece.title,
                words: words(.piece(piece.id), line?.text, standIn: own.isEmpty ? piece.title : own),
                kind: line?.kind, detail: JournalWords.detail(piece), isWorking: piece.standing == .working, isAsking: false,
                unsent: piece.unsent, changes: piece.changes, model: piece.model, agent: piece.agent,
                profileID: piece.profileID, sessionID: piece.sessionID, last: piece.last)
        }
    }
}
