import CodingAgentKit
import Foundation

/// The times a transcript wears between its messages, each written once. Writing a date the way the
/// person's settings ask costs a phone a good part of a millisecond, and a long chat wears dozens of
/// them on every word that arrives. They are written again on another day, when "Today" no longer
/// says the same, and under another locale or time zone.
final class TranscriptStamps {
    private var written: [Date: String] = [:]
    private var day = DateInterval(start: .distantPast, duration: 0)
    private var locale = Locale.current
    private var zone = TimeZone.current

    func words(for date: Date) -> String {
        if !day.contains(Date()) || locale != Locale.current || zone != TimeZone.current { startOver() }
        if let known = written[date] { return known }
        let made = ChatRowBuilder.relativeTimestamp(date)
        written[date] = made
        return made
    }

    private func startOver() {
        written = [:]
        locale = Locale.current
        zone = TimeZone.current
        day = Calendar.current.dateInterval(of: .day, for: Date()) ?? DateInterval(start: .distantPast, duration: 0)
    }
}

/// Which messages wear their time. A transcript says when it was only where the person came back to
/// it after a while and where a day begins: an agent at work writes at every hour, and a time over
/// each thing it said breaks up the reading and tells nobody anything. Any other message says its
/// time in the menu a hold on it opens. Nothing is dated without a message before it.
struct TranscriptDating {
    /// How long after the message before it one of the person's own has to come to be dated.
    static let gap: TimeInterval = 300

    private var last: Date?
    private var dayEnd = Date.distantPast

    init(after previous: Date? = nil) {
        if let previous { saw(previous) }
    }

    func dates(_ role: MessageRole, at date: Date) -> Bool {
        guard let last else { return false }
        return date >= dayEnd || (role == .user && date.timeIntervalSince(last) > Self.gap)
    }

    /// Takes a message as read. The calendar is asked once a day of the transcript, never once a
    /// message, since this runs over every message on every word that arrives.
    mutating func saw(_ date: Date) {
        let newest = max(date, last ?? date)
        last = newest
        guard newest >= dayEnd else { return }
        dayEnd = Calendar.current.dateInterval(of: .day, for: newest)?.end ?? .distantFuture
    }
}
