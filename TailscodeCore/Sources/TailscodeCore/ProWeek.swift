import Foundation

/// Seven days of every Pro feature, once per device, and only the days the copy is put to use are spent: a day counts when
/// the person steers an agent or opens the app with a server the week lent, so a quiet stretch costs nothing. It starts
/// at the gate the person just met (their first steer, the second server, Delegate, the Pro sheet). Nothing is charged
/// and nothing renews. What it lends is honest about coming back: steering is part of Pro again afterwards while watching
/// stays, and a server added during the week rests once it is over (still saved, never deleted) until Pro is bought, the
/// person choosing which server stays connected. Servers configured before the week are never taken away.
///
/// The week is the days it has spent, so a relaunch and a reinstall agree, and a clock wound back reads as the latest
/// day spent instead of a new one.
public enum ProWeek {
    public static let days = 7

    /// What a device remembers of its week: the days spent, as `day(of:timeZone:)` numbers them, and whether it is over.
    public struct Record: Equatable, Sendable, Codable {
        public var spent: [Int]
        public var isOver: Bool

        public init(spent: [Int] = [], isOver: Bool = false) {
            self.spent = spent
            self.isOver = isOver
        }
    }

    public enum Phase: Equatable, Sendable {
        case notStarted
        /// `used` days are spent, today among them once it counts. `endsAt` is set on the last day alone: its midnight.
        case active(used: Int, endsAt: Date?)
        case ended

        public var isActive: Bool {
            if case .active = self { return true }
            return false
        }

        public var hasEnded: Bool { self == .ended }
    }

    /// The day `date` falls on where the person is, numbered so that the next day is one more.
    public static func day(of date: Date, timeZone: TimeZone = .current) -> Int {
        Int(((date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))) / 86_400).rounded(.down))
    }

    /// The week runs while a day is left to spend, and through the whole of the seventh day once that is spent.
    public static func phase(_ record: Record, now: Date, timeZone: TimeZone = .current) -> Phase {
        guard let latest = record.spent.max() else { return .notStarted }
        guard !record.isOver else { return .ended }
        let used = record.spent.count
        guard used >= days else { return .active(used: used, endsAt: nil) }
        guard day(of: now, timeZone: timeZone) <= latest else { return .ended }
        let zoned = calendar(timeZone)
        let midnight = zoned.date(byAdding: .day, value: 1, to: zoned.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        return .active(used: used, endsAt: midnight)
    }

    /// The record after the copy was put to use at `now`: today joins the days spent unless it is one already, and a
    /// week whose days are gone is closed for good, so nothing reopens it.
    public static func spending(_ record: Record, now: Date, timeZone: TimeZone = .current) -> Record {
        var next = closing(record, now: now, timeZone: timeZone)
        guard !next.isOver else { return next }
        let today = max(day(of: now, timeZone: timeZone), next.spent.max() ?? .min)
        if !next.spent.contains(today), next.spent.count < days { next.spent.append(today) }
        return next
    }

    /// The record with a week that has run out marked as over.
    public static func closing(_ record: Record, now: Date, timeZone: TimeZone = .current) -> Record {
        guard !record.isOver, phase(record, now: now, timeZone: timeZone) == .ended else { return record }
        return Record(spent: record.spent, isOver: true)
    }

    /// "Pro week · 3 of 7 days used", or "Pro week · last day" on the seventh, which keeps every catalog line free of
    /// plurals.
    public static func progressText(used: Int) -> String {
        used >= days
            ? Localized.text("Pro week · last day") : Localized.text("Pro week · %1$lld of %2$lld days used", used, days)
    }

    public static var offerTitle: String { Localized.text("Try every Pro feature free for a week") }

    /// What the week is, said before it starts: what it opens, how its days are counted, that it costs nothing, and what
    /// stays afterwards.
    public static var offerBody: String {
        Localized.text(
            "Sending, approving and answering, unlimited servers, Delegate and every Live Activity, for seven days. Only the days you use Tailscode count. Nothing is charged and nothing renews. Afterwards you keep watching every session.")
    }

    public static var startTitle: String { Localized.text("Start My Free Pro Week") }

    /// The line the Pro sheet leads with while the week runs.
    public static func runningLine(used: Int) -> String {
        used >= days
            ? Localized.text(
                "Today is the last day of your Pro week. Get Pro to keep sending, approving and answering after it.")
            : Localized.text(
                "%1$lld of the %2$lld days of your Pro week are used. Get Pro to keep sending, approving and answering after it.",
                used, days)
    }

    public static var endedTitle: String { Localized.text("Your Pro week has ended") }

    /// The one note after the week: what the copy keeps and what is Pro again, then which servers rest, if any do.
    public static func endedBody(kept: [String], resting: [String]) -> String {
        let line = Localized.text(
            "You keep watching every session. Sending, approving and answering are part of Tailscode Pro again.")
        guard !resting.isEmpty else { return line }
        return line + "\n\n"
            + Localized.text(
                "Connected: %1$@. Resting until you get Pro: %2$@. Nothing is deleted, and you can choose which server stays connected.",
                kept.formatted(.list(type: .and)), resting.formatted(.list(type: .and)))
    }

    public static var restingTitle: String { Localized.text("Resting") }

    public static var restingDetail: String { Localized.text("Resting until you get Pro. Nothing is deleted.") }

    public static var useInsteadTitle: String { Localized.text("Keep This Server Connected") }

    /// The choice when more than one server stays connected: which of them rests in its place.
    public static func useInsteadOf(_ name: String) -> String {
        Localized.text("Keep Connected Instead of %@", name)
    }

    public static var chooseServerTitle: String { Localized.text("Choose Server") }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// Which saved servers stay connected and which rest. Nothing rests unless a week lent it: Pro, a week still running, or
/// no server ever added during one all leave every server connected. A server an earlier week lent rests whenever no
/// week runs, so a copy that has its week again wakes it for those days and no longer. After the week the free
/// copy keeps as many servers as it had when the week began (at least `ProOffer.freeServerLimit`), chosen in this order:
/// the person's own picks, most recent first, then the servers that were already there, then the ones the week added, each
/// in the order they were saved. Deleting a connected server therefore wakes the next one rather than leaving none.
public enum ServerAllowance {
    public static func resting(
        saved: [String], lent: Set<String>, picks: [String], keeps: Int, isPro: Bool, phase: ProWeek.Phase
    ) -> Set<String> {
        guard !isPro, !phase.isActive, saved.contains(where: lent.contains) else { return [] }
        let budget = max(ProOffer.freeServerLimit, keeps)
        let order = picks.filter(saved.contains)
            + saved.filter { !lent.contains($0) }
            + saved.filter(lent.contains)
        var connected: [String] = []
        for id in order where !connected.contains(id) && connected.count < budget {
            connected.append(id)
        }
        return Set(saved).subtracting(connected)
    }

    /// The picks after the person keeps `id` connected in place of `replacing`: `id` first, then every server connected
    /// now except `replacing`, so exactly the one asked for goes to rest.
    public static func keep(_ id: String, replacing: String, connected: [String]) -> [String] {
        [id] + connected.filter { $0 != id && $0 != replacing }
    }
}

/// The ids of the servers resting after the Pro week, written beside the saved profiles so an extension that reads those
/// profiles on its own (the Mac widget's usage fetch) leaves the resting ones alone too.
public enum RestingServersFile {
    public static let name = "resting-servers.json"

    public static func read(in directory: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)),
            let ids = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return Set(ids)
    }

    /// Writes the set, or removes the file when nothing rests, and leaves an unchanged file alone.
    public static func write(_ ids: Set<String>, in directory: URL) {
        let url = directory.appendingPathComponent(name)
        guard ids != read(in: directory) else { return }
        if ids.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard let data = try? JSONEncoder().encode(ids.sorted()) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
