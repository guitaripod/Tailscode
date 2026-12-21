import Foundation

/// A calendar day written as servers and stores write it, `yyyy-MM-dd` in Gregorian digits, read
/// and written in one time zone. The digits are Gregorian whatever calendar the person reads in:
/// a Buddhist or Japanese calendar would otherwise write this year as 2569 or 8 and never meet
/// the server's keys. It is arithmetic over a Gregorian calendar rather than a date formatter,
/// because a formatter costs an ICU object to make and a shared lock to use, and a usage window
/// reads hundreds of keys at once.
struct DayKey: Sendable {
    private let gregorian: Calendar

    init(timeZone: TimeZone) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        self.gregorian = gregorian
    }

    /// Keys for days as `calendar` draws its days: the same time zone, Gregorian digits.
    init(_ calendar: Calendar) {
        self.init(timeZone: calendar.timeZone)
    }

    func string(from date: Date) -> String {
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return Self.digits(parts.year ?? 0, 4) + "-" + Self.digits(parts.month ?? 0, 2) + "-"
            + Self.digits(parts.day ?? 0, 2)
    }

    /// The first moment of the day a key names, nil for anything that is not a real day.
    func date(from key: String) -> Date? {
        let bytes = Array(key.utf8)
        guard bytes.count == 10, bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-"),
            let year = Self.number(bytes[0..<4]), let month = Self.number(bytes[5..<7]),
            let day = Self.number(bytes[8..<10]), (1...12).contains(month), day >= 1,
            let date = gregorian.date(from: DateComponents(year: year, month: month, day: day))
        else { return nil }
        guard gregorian.component(.day, from: date) == day else { return nil }
        return date
    }

    private static func number(_ bytes: ArraySlice<UInt8>) -> Int? {
        var value = 0
        for byte in bytes {
            guard byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") else { return nil }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return value
    }

    private static func digits(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return text.count >= width ? text : String(repeating: "0", count: width - text.count) + text
    }
}
