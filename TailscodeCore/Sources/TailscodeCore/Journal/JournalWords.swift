import Foundation

/// Every word the Journal says that the model did not write, the same on every client.
public enum JournalWords {
    public static var title: String { Localized.text("Journal") }
    public static var symbol: String { "book.pages" }
    public static var summary: String { Localized.text("What your agents did, a page a day") }
    static var untitled: String { Localized.text("Untitled chat") }

    public static var day: String { Localized.text("Days") }
    public static var week: String { Localized.text("Weeks") }
    public static var earlier: String { Localized.text("Earlier") }
    public static var later: String { Localized.text("Later") }
    public static var today: String { Localized.text("Today") }
    public static var rewrite: String { Localized.text("Write It Again") }
    public static var share: String { Localized.text("Share") }
    public static var retry: String { Localized.text("Try Again") }
    public static var turnOn: String { Localized.text("Open Settings") }
    public static var addServer: String { Localized.text("Add a Server") }
    public static var talks: String { Localized.text("Asked and answered") }
    public static var waiting: String { Localized.text("Waiting for you") }
    public static var otherProjects: String { Localized.text("Other projects") }
    public static var working: String { Localized.text("Working") }
    public static var showLess: String { Localized.text("Show less") }
    public static func showMore(_ count: Int) -> String { Localized.text("%d more", count) }

    /// The span as the page's own name: Today, Yesterday, a weekday with its date, or seven days by
    /// the first and the last of them.
    public static func name(_ span: JournalSpan, now: Date = Date(), calendar: Calendar = .journal) -> String {
        let today = ChatDay(now, calendar: calendar)
        switch span {
        case .day(let day):
            if day == today { return Self.today }
            if day == today.adding(days: -1, calendar: calendar) { return Localized.text("Yesterday") }
            return date(day.start(in: calendar), "EEEEdMMMM", calendar)
        case .week(let day):
            let isNewest = span == .week(of: today, now: now, calendar: calendar)
            return isNewest ? Localized.text("Last %d days", span.dayCount) : dates(day, calendar)
        }
    }

    /// The date under the name, for a span whose name is not one.
    public static func date(_ span: JournalSpan, now: Date = Date(), calendar: Calendar = .journal) -> String {
        switch span {
        case .day(let day): date(day.start(in: calendar), "EEEEdMMMM", calendar)
        case .week(let day): dates(day, calendar)
        }
    }

    private static func dates(_ first: ChatDay, _ calendar: Calendar) -> String {
        let last = first.adding(days: 6, calendar: calendar)
        return date(first.start(in: calendar), "dMMM", calendar) + " – " + date(last.start(in: calendar), "dMMM", calendar)
    }

    static func date(_ date: Date, _ template: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    public static func weekday(_ day: ChatDay, calendar: Calendar = .journal) -> String {
        date(day.start(in: calendar), "EEE", calendar)
    }

    public static func changes(_ count: Int) -> String {
        count == 1 ? Localized.text("1 change") : Localized.text("%@ changes", ChatListStatus.count(count))
    }

    public static func chats(_ count: Int) -> String {
        count == 1 ? Localized.text("1 chat") : Localized.text("%@ chats", ChatListStatus.count(count))
    }

    static func turns(_ count: Int) -> String {
        count == 1 ? Localized.text("1 turn") : Localized.text("%@ turns", ChatListStatus.count(count))
    }

    /// The page in one line of numbers.
    public static func count(_ page: JournalPage) -> String {
        [page.changes > 0 ? changes(page.changes) : nil, page.chats > 0 ? chats(page.chats) : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// What the page is headed until the model has written something better, and where nobody
    /// writes: how much changed in which projects, or what was talked about.
    public static func heading(_ page: JournalPage) -> String {
        let names = page.chapters.prefix(3).map(\.name)
        guard !names.isEmpty else {
            return page.talks.first?.title ?? quiet(page.span)
        }
        return Localized.text("%1$@ across %2$@", changes(page.changes), names.formatted(.list(type: .and)))
    }

    /// The words on a figure's tile and under it.
    public static func figures(_ page: JournalPage) -> [(value: String, name: String)] {
        var tiles: [(String, String)] = []
        func add(_ count: Int, _ one: String, _ many: String) {
            if count > 0 { tiles.append((ChatListStatus.count(count), count == 1 ? one : many)) }
        }
        add(page.changes, Localized.text("change"), Localized.text("changes"))
        add(page.chats, Localized.text("chat"), Localized.text("chats"))
        add(page.chapters.count, Localized.text("project"), Localized.text("projects"))
        add(page.files, Localized.text("file"), Localized.text("files"))
        if let figures = page.figures {
            add(figures.turns, Localized.text("turn"), Localized.text("turns"))
            if figures.estimateUSD > 0 {
                tiles.append((Money.estimate(figures.estimateUSD), Localized.text("at API prices")))
            }
        }
        return tiles
    }

    /// A row's sentence where the model writes none: what the chat's largest change says, or
    /// nothing for a chat that changed nothing, whose title is all there is.
    public static func line(_ piece: JournalPage.Piece) -> String {
        guard let change = piece.changes.max(by: { $0.subject.count < $1.subject.count }) else { return "" }
        return JournalText.lead(change.subject)
    }

    /// The small print of a row: how much, where else, and what has not left its machine.
    public static func detail(_ piece: JournalPage.Piece) -> String {
        var parts: [String] = []
        if !piece.changes.isEmpty { parts.append(changes(piece.changes.count)) }
        if !piece.alsoIn.isEmpty {
            parts.append(Localized.text("also in %@", piece.alsoIn.prefix(2).formatted(.list(type: .and))))
        }
        if let release = piece.changes.last(where: { $0.release != nil })?.release {
            parts.append(Localized.text("released in %@", release))
        }
        if piece.unsent > 0 { parts.append(unsent(piece.unsent)) }
        return parts.joined(separator: " · ")
    }

    public static func unsent(_ count: Int) -> String { Localized.text("%d not pushed", count) }

    /// What the hour under the sun held, or on a page of seven days the day: an hour out of 168 is
    /// too little of the page to say anything of it.
    public static func hour(_ page: JournalPage, at index: Int, calendar: Calendar = .journal) -> (time: String, detail: String) {
        if !page.days.isEmpty { return self.day(page.days[page.stop(of: index)], calendar) }
        let interval = page.span.interval(calendar: calendar)
        let start = interval.start.addingTimeInterval(interval.duration * Double(index) / Double(max(page.hours.count, 1)))
        let time = date(start, "jmm", calendar)
        let hour = page.hours[index]
        if let lived = page.lived, Double(index) / Double(page.hours.count) > lived {
            return (time, Localized.text("Still to come"))
        }
        guard !hour.isEmpty else { return (time, Localized.text("Nothing moved")) }
        var parts: [String] = []
        if hour.changes > 0 { parts.append(changes(hour.changes)) }
        if hour.turns > 0 { parts.append(turns(hour.turns)) }
        if !hour.projects.isEmpty { parts.append(hour.projects.prefix(2).formatted(.list(type: .and))) }
        return (time, parts.joined(separator: " · "))
    }

    private static func day(_ day: JournalPage.Day, _ calendar: Calendar) -> (time: String, detail: String) {
        let time = date(day.day.start(in: calendar), "EEEEdMMM", calendar)
        if day.isAhead { return (time, Localized.text("Still to come")) }
        let parts = [day.changes > 0 ? changes(day.changes) : nil, day.chats > 0 ? chats(day.chats) : nil].compactMap { $0 }
        return (time, parts.isEmpty ? Localized.text("Nothing moved") : parts.joined(separator: " · "))
    }

    /// The land in words, for whoever cannot see it.
    public static func land(_ page: JournalPage, calendar: Calendar = .journal) -> String {
        guard let peak = page.hours.indices.max(by: { weight(page.hours[$0]) < weight(page.hours[$1]) }),
            !page.hours[peak].isEmpty
        else { return quiet(page.span) }
        let hour = hour(page, at: peak, calendar: calendar)
        return Localized.text("Busiest at %@: %@", hour.time, hour.detail)
    }

    private static func weight(_ hour: JournalPage.Hour) -> Int { hour.changes * 3 + hour.turns * 2 }

    public static func gathering(_ span: JournalSpan) -> String {
        span.isWeek ? Localized.text("Reading the week…") : Localized.text("Reading the day…")
    }

    static func quiet(_ span: JournalSpan) -> String {
        span.isWeek ? Localized.text("A quiet week") : Localized.text("A quiet day")
    }

    /// The headline and the sentence of a page with nothing on it to read.
    public static func empty(_ reading: JournalReading) -> (title: String, detail: String)? {
        switch reading.phase {
        case .quiet:
            let isLive = reading.page?.isLive == true
            return (
                isLive && !reading.span.isWeek ? Localized.text("Nothing yet today") : quiet(reading.span),
                isLive ? Localized.text("The land rises as your agents work.") : Localized.text("No chat moved.")
            )
        case .unreachable:
            return (
                Localized.text("None of your computers answered"),
                Localized.text("The Journal is read from them each time. Check that one is awake and on Tailscale.")
            )
        case .noServers:
            return (
                Localized.text("The Journal needs a computer"),
                Localized.text("Add the computer your agents work on, and each day gets a page here.")
            )
        case .gathering, .writing, .written, .plain: return nil
        }
    }

    /// Why there are no sentences, and whether the person can do something about it.
    public static func silence(_ silence: JournalSilence, device: String, hasWords: Bool) -> String? {
        switch silence {
        case .missing: Localized.text("The numbers and the chats are all here. The sentences are written by Apple Intelligence, which %@ does not have.", device)
        case .foreign: Localized.text("The numbers and the chats are all here. The sentences are written by Apple Intelligence, which %@ does not have in this language.", device)
        case .off: Localized.text("Turn on Apple Intelligence and it writes this page for you, on %@ and nowhere else.", device)
        case .fetching: Localized.text("Apple Intelligence is still being downloaded. The page is written once it is here.")
        case .hot: Localized.text("%@ is warm, so the writing waits until it has cooled.", device.prefix(1).uppercased() + device.dropFirst())
        case .lowPower: Localized.text("Low Power Mode is on, so the writing waits.")
        case .behind: nil
        case .heldBack, .failed:
            hasWords
                ? Localized.text("The writing stopped halfway.") : Localized.text("Apple Intelligence could not write this page just now.")
        case .muted: nil
        }
    }

    /// Who wrote it, for the foot of the page.
    public static func signature(_ telling: JournalTelling) -> String {
        Localized.text(
            "Written by %@ on %@. The numbers are counted, and a sentence can be wrong: press one to open its chat.",
            telling.writer, telling.place)
    }

    /// What the page leaves out and why.
    public static func caveats(_ page: JournalPage) -> [String] {
        var lines: [String] = []
        if page.missing.count == 1 {
            lines.append(Localized.text("%@ did not answer, so its chats are not on this page.", page.missing[0]))
        } else if page.missing.count > 1 {
            lines.append(Localized.text("%@ did not answer, so their chats are not on this page.", page.missing.formatted(.list(type: .and))))
        }
        if page.isShort { lines.append(Localized.text("There were more changes than your computers list, so this is counted short.")) }
        return lines
    }

    /// The page as text to send on.
    public static func plain(_ reading: JournalReading) -> String {
        guard let page = reading.page else { return "" }
        var lines = [date(reading.span), reading.telling?.headline ?? heading(page)]
        if let lede = reading.telling?.lede { lines.append(lede) }
        for chapter in page.chapters {
            lines.append("")
            lines.append(chapter.name + " · " + changes(chapter.changes))
            for piece in chapter.pieces.prefix(JournalPlan.perChapter) {
                lines.append("• " + (reading.telling?.lines[piece.id]?.text ?? line(piece)))
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension JournalPage {
    /// How many things there are to say along the shore: an hour at a time on a day, a day at a
    /// time on seven.
    public var stops: Int { days.isEmpty ? hours.count : days.count }

    /// Which of them an hour belongs to.
    public func stop(of hour: Int) -> Int { min(max(hour * stops / max(hours.count, 1), 0), max(stops - 1, 0)) }

    /// Whether nothing moved there.
    public func isStill(at stop: Int) -> Bool {
        days.isEmpty ? hours[stop].isEmpty : days[stop].changes == 0 && days[stop].chats == 0
    }
}
