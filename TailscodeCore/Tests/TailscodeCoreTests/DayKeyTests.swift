import Foundation
import Testing
@testable import TailscodeCore

@Suite("Day keys are the servers' Gregorian days, read and written without a formatter")
struct DayKeyTests {
    private static let zones = [
        "UTC", "Europe/Helsinki", "America/New_York", "Asia/Kolkata", "Pacific/Chatham",
        "Australia/Lord_Howe", "America/St_Johns", "America/Sao_Paulo", "Pacific/Kiritimati",
        "Pacific/Pago_Pago",
    ].compactMap(TimeZone.init(identifier:))

    private static func formatter(_ zone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    @Test(arguments: zones)
    func everyMomentIsWrittenAsAFormatterWritesIt(zone: TimeZone) {
        let keys = DayKey(timeZone: zone)
        let formatter = Self.formatter(zone)
        var seed: UInt64 = 0xDA7E
        for _ in 0..<600 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let moment = Date(timeIntervalSince1970: Double(seed >> 31 % 7_258_118_400) - 2_208_988_800)
            #expect(keys.string(from: moment) == formatter.string(from: moment), "\(moment)")
        }
        var transition = Date(timeIntervalSince1970: 1_700_000_000)
        for _ in 0..<12 {
            guard let next = zone.nextDaylightSavingTimeTransition(after: transition) else { break }
            for offset in [-3601.0, -1, 0, 1, 3601] {
                let moment = next.addingTimeInterval(offset)
                #expect(keys.string(from: moment) == formatter.string(from: moment))
            }
            transition = next
        }
    }

    @Test(arguments: zones)
    func everyDayIsReadAsAFormatterReadsIt(zone: TimeZone) {
        let keys = DayKey(timeZone: zone)
        let formatter = Self.formatter(zone)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = zone
        var day = gregorian.date(from: DateComponents(year: 2023, month: 12, day: 25))!
        for _ in 0..<400 {
            let key = formatter.string(from: day)
            #expect(keys.date(from: key) == formatter.date(from: key), "\(key)")
            #expect(keys.string(from: keys.date(from: key)!) == key)
            day = gregorian.date(byAdding: .day, value: 1, to: day)!
        }
    }

    @Test func onlyARealDayIsADay() {
        let keys = DayKey(timeZone: .gmt)
        for key in ["2026-02-30", "2026-13-01", "2026-00-10", "2026-01-00", "2026-1-01", "20260101",
            "2026-01-01 ", "abcd-ef-gh", "", "2026−01−01", "2026-02-29", "2023-04-31"] {
            #expect(keys.date(from: key) == nil, "\(key)")
        }
        #expect(keys.date(from: "2024-02-29") != nil)
    }

    /// A number formatter goes through a double, so the two are compared where a double is exact.
    @Test func aCountIsGroupedInThreesAsAnEnglishFormatterGroupsIt() {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.usesGroupingSeparator = true
        var seed: UInt64 = 0xC0FFEE
        var values = [0, 1, -1, 999, 1000, -1000, 999_999, 1_000_000, 1 << 53, -(1 << 53)]
        for _ in 0..<3000 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            values.append(Int(truncatingIfNeeded: seed) >> Int(11 + seed % 50))
        }
        for value in values {
            #expect(Money.grouped(value) == formatter.string(from: NSNumber(value: value)), "\(value)")
        }
        #expect(Money.dollars(1234.4) == "$1,234")
        #expect(Money.dollars(999_999.6) == "$1,000,000")
    }
}
