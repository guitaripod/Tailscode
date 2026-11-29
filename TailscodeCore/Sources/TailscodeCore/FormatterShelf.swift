import Foundation

/// Date formatters made once for each shape and kept. Making one is the expensive part: a
/// `DateFormatter` set from a template asks ICU for the locale's pattern, a millisecond or more of
/// an iPhone XS's main thread, and Home's quota strip asked for a few on every rebuild. A
/// formatter is used under the shelf's lock, so none is used from two threads at once on a
/// Foundation that does not promise that is safe.
public final class FormatterShelf: @unchecked Sendable {
    public static let shared = FormatterShelf()

    private struct Key: Hashable {
        let template: String
        let calendar: Calendar
        let locale: Locale
    }

    private let lock = NSLock()
    private var formatters: [Key: DateFormatter] = [:]
    private static let most = 64

    /// `date` in the pattern `template` names for `locale`, in `calendar` and its time zone.
    public func string(from date: Date, template: String, calendar: Calendar, locale: Locale) -> String {
        let key = Key(template: template, calendar: calendar, locale: locale)
        lock.lock()
        defer { lock.unlock() }
        if let kept = formatters[key] { return kept.string(from: date) }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        if formatters.count >= Self.most { formatters.removeAll() }
        formatters[key] = formatter
        return formatter.string(from: date)
    }
}
