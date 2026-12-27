import Foundation

/// How a length of time is written, everywhere in the app and on every client.
///
/// There are five ways, and which one is used says what kind of time it is:
///
/// - ``brief(_:)``, "12m", "1h 05m": how long something took altogether, in a list or a summary.
/// - ``running(_:)``, "4m 05s": one piece of work, while it runs and once it is over.
/// - ``stopwatch(_:)``, "4:05": what is played, recorded, rendered or spoken.
/// - ``age(_:)``, "3h": how long ago, in the one unit that matters.
/// - ``left(_:)``, "2h 05m", "3d 4h": how long until.
///
/// A figure is cut and never rounded up, so one that runs and the same one once it is over agree, and
/// the smaller unit always has two digits, so a clock that ticks does not move what is beside it.
public enum Elapsed {
    /// Seconds under a minute, then minutes, then hours and minutes. A round hour is said alone, and
    /// from a hundred hours on the minutes are no news.
    public static func brief(_ interval: TimeInterval) -> String {
        let total = whole(interval)
        if total < 60 { return Unit.second(total) }
        if total < 3_600 { return Unit.minute(total / 60) }
        let minutes = total % 3_600 / 60
        guard minutes > 0, total < 360_000 else { return Unit.hour(total / 3_600) }
        return pair(Unit.hour(total / 3_600), Unit.minute(minutes, wide: true))
    }

    /// Down to the second under an hour, and to the minute past it.
    public static func running(_ interval: TimeInterval) -> String {
        let total = whole(interval)
        if total < 60 { return Unit.second(total) }
        if total < 3_600 { return pair(Unit.minute(total / 60), Unit.second(total % 60, wide: true)) }
        return pair(Unit.hour(total / 3_600), Unit.minute(total % 3_600 / 60, wide: true))
    }

    /// ``running(_:)`` for a length that stands still, an estimate or a difference: a whole minute goes
    /// without its zero seconds.
    public static func still(_ interval: TimeInterval) -> String {
        let total = interval.rounded()
        return total.truncatingRemainder(dividingBy: 60) == 0 ? brief(total) : running(total)
    }

    /// ``running(_:)`` with a tenth under ten seconds, for a figure that is read against another one: a
    /// first word after 0.8 seconds is not one after 0.3.
    public static func precise(_ interval: TimeInterval) -> String {
        let tenths = (max(0, interval.isFinite ? interval : 0) * 10).rounded() / 10
        guard tenths < 10 else { return running(interval) }
        return Unit.second.said(String(format: "%.1f", tenths))
    }

    public static func precise(milliseconds: Int) -> String { precise(TimeInterval(milliseconds) / 1_000) }

    /// A stopwatch's face: "4:05", and past the hour "1:02:07".
    public static func stopwatch(_ interval: TimeInterval) -> String {
        let total = whole(interval)
        let end = two(total % 3_600 / 60, padded: total >= 3_600) + ":" + two(total % 60, padded: true)
        return total >= 3_600 ? "\(total / 3_600):\(end)" : end
    }

    /// The largest unit that still says something: "42s", "12m", "3h", "2d".
    public static func age(_ interval: TimeInterval) -> String {
        let total = whole(interval)
        switch total {
        case ..<60: return Unit.second(total)
        case ..<3_600: return Unit.minute(total / 60)
        case ..<86_400: return Unit.hour(total / 3_600)
        default: return Unit.day(total / 86_400)
        }
    }

    public static func age(of date: Date, asOf now: Date = Date()) -> String {
        age(now.timeIntervalSince(date))
    }

    /// "3h ago".
    public static func ago(_ date: Date, asOf now: Date = Date()) -> String {
        Localized.text("%@ ago", age(of: date, asOf: now))
    }

    /// Never seconds: nobody waits for a reset by the second.
    public static func left(_ interval: TimeInterval) -> String {
        let total = whole(interval)
        if total < 3_600 { return Unit.minute(total / 60) }
        guard total >= 86_400 else { return brief(interval) }
        return pair(Unit.day(total / 86_400), Unit.hour(total % 86_400 / 3_600))
    }

    /// The figure in whole words, for a screen reader: "1 hour 5 minutes".
    public static func spoken(_ interval: TimeInterval) -> String {
        let total = whole(interval)
        let hours = total / 3_600
        let minutes = total % 3_600 / 60
        let rest = total % 60
        var parts: [String] = []
        if hours > 0 { parts.append(hours == 1 ? Localized.text("1 hour") : Localized.text("%lld hours", hours)) }
        if minutes > 0 {
            parts.append(minutes == 1 ? Localized.text("1 minute") : Localized.text("%lld minutes", minutes))
        }
        if rest > 0 || parts.isEmpty {
            parts.append(rest == 1 ? Localized.text("1 second") : Localized.text("%lld seconds", rest))
        }
        return parts.dropFirst().reduce(parts[0]) { Localized.text("%1$@ %2$@", $0, $1) }
    }

    /// Whole seconds of any interval, one that no clock could have measured included.
    private static func whole(_ interval: TimeInterval) -> Int {
        guard interval.isFinite else { return 0 }
        return Int(min(max(0, interval), 1e12))
    }

    private static func two(_ value: Int, padded: Bool) -> String {
        padded && value < 10 ? "0\(value)" : String(value)
    }

    private static let gap = Localized.text("%1$@ %2$@", "", "")

    private static func pair(_ large: String, _ small: String) -> String { large + gap + small }

    /// A unit as the reader's language writes it after a number, taken apart once: a list words its rows
    /// by the thousand, and formatting each through the catalogue costs more than the rest of the row.
    private struct Unit {
        static let second = Unit("%@s")
        static let minute = Unit("%@m")
        static let hour = Unit("%@h")
        static let day = Unit("%@d")

        let before: String
        let after: String

        init(_ key: String) {
            let parts = Localized.text(key).components(separatedBy: "%@")
            before = parts[0]
            after = parts.count > 1 ? parts[1] : ""
        }

        func said(_ figure: String) -> String { before + figure + after }

        func callAsFunction(_ value: Int, wide: Bool = false) -> String { said(two(value, padded: wide)) }
    }
}
