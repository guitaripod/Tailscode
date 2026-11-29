import Foundation
import Testing

@testable import TailscodeCore

struct FormatterShelfTests {
    private let date = Date(timeIntervalSince1970: 1_795_000_000)

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .current
        return calendar
    }

    @Test("a kept formatter writes what a fresh one writes, for each locale and time zone")
    func keptMatchesFresh() {
        for (zone, locale) in [("Europe/Helsinki", "en_GB"), ("America/New_York", "en_US"), ("Asia/Tokyo", "ja_JP")] {
            let calendar = calendar(zone)
            let fresh = DateFormatter()
            fresh.calendar = calendar
            fresh.locale = Locale(identifier: locale)
            fresh.timeZone = calendar.timeZone
            fresh.setLocalizedDateFormatFromTemplate("EEEjm")
            for _ in 0..<2 {
                let kept = FormatterShelf.shared.string(
                    from: date, template: "EEEjm", calendar: calendar, locale: Locale(identifier: locale))
                #expect(kept == fresh.string(from: date))
            }
        }
    }

    @Test("a day is written as a date, with the year only when it is not this one")
    func day() {
        let clock = RangeClock(calendar: calendar("UTC"), locale: Locale(identifier: "en_GB"))
        #expect(clock.day(date, now: date) == "18 Nov")
        #expect(clock.day(date, now: date.addingTimeInterval(400 * 86_400)) == "18 Nov 2026")
    }

    @Test("another time zone or template is another formatter, never the kept one")
    func shapeMatters() {
        let locale = Locale(identifier: "en_GB")
        let helsinki = FormatterShelf.shared.string(
            from: date, template: "jm", calendar: calendar("Europe/Helsinki"), locale: locale)
        let tokyo = FormatterShelf.shared.string(
            from: date, template: "jm", calendar: calendar("Asia/Tokyo"), locale: locale)
        let withDay = FormatterShelf.shared.string(
            from: date, template: "EEEjm", calendar: calendar("Europe/Helsinki"), locale: locale)
        #expect(helsinki != tokyo)
        #expect(withDay != helsinki)
        #expect(withDay.hasSuffix(helsinki))
    }
}
