import Foundation
import Testing

@testable import TailscodeCore

@Suite("Setup reminder")
struct SetupReminderTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Helsinki")!
        return calendar
    }

    private func moment(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(
            calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute)))
    }

    @Test("every time on offer is still to come, whatever the clock says now")
    func alwaysAhead() throws {
        for hour in 0..<24 {
            let now = try moment(10, hour, 59)
            for reminder in SetupReminder.offered(at: now, calendar: calendar) {
                #expect(reminder.date(from: now, calendar: calendar) > now)
            }
        }
    }

    @Test("this evening is offered until five, and is seven o'clock")
    func evening() throws {
        let afternoon = try moment(10, 14)
        #expect(SetupReminder.offered(at: afternoon, calendar: calendar) == [.hour, .evening, .morning])
        #expect(SetupReminder.evening.date(from: afternoon, calendar: calendar) == (try moment(10, 19)))
        #expect(SetupReminder.offered(at: try moment(10, 17), calendar: calendar) == [.hour, .morning])
    }

    @Test("tomorrow morning is nine o'clock, across the night the clocks change too")
    func morning() throws {
        #expect(SetupReminder.morning.date(from: try moment(10, 22), calendar: calendar) == (try moment(11, 9)))
        #expect(SetupReminder.morning.date(from: try moment(27, 22), calendar: calendar) == (try moment(28, 9)))
    }
}
