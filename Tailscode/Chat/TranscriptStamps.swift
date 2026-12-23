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
