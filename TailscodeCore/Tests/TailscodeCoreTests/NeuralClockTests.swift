import Foundation
import Testing

@testable import TailscodeCore

@Suite("A step's wall clock")
struct NeuralClockTests {
    @Test("PROPERTY: the clock reads what a formatter reads, for any moment in any zone, across clock changes")
    func readsAsAFormatterDoes() {
        let zones = ["UTC", "Europe/Helsinki", "America/New_York", "Asia/Kolkata", "Pacific/Chatham", "Australia/Lord_Howe", "America/St_Johns"]
            .compactMap(TimeZone.init(identifier:))
        var generator = SystemRandomNumberGenerator()
        var moments: [Date] = [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: -1), Date(timeIntervalSince1970: -86_400.5)]
        for zone in zones {
            var transition = Date(timeIntervalSince1970: 1_700_000_000)
            for _ in 0..<6 {
                guard let next = zone.nextDaylightSavingTimeTransition(after: transition) else { break }
                moments += [next.addingTimeInterval(-1), next, next.addingTimeInterval(0.999)]
                transition = next
            }
        }
        for _ in 0..<3000 {
            let whole = Double(Int.random(in: -2_000_000_000...4_000_000_000, using: &generator))
            moments += [whole, whole + 0.0004, whole + 0.9996, whole - 0.0004, whole + Double.random(in: 0..<1, using: &generator)]
                .map(Date.init(timeIntervalSince1970:))
        }
        for zone in zones {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = zone
            formatter.dateFormat = "HH:mm:ss"
            for moment in moments where NeuralReading.clock(moment, timeZone: zone) != formatter.string(from: moment) {
                Issue.record("\(moment.timeIntervalSince1970) in \(zone.identifier): \(NeuralReading.clock(moment, timeZone: zone)) vs \(formatter.string(from: moment))")
                return
            }
        }
    }
}
