import Foundation

/// When somebody who met setup away from their computer wants to hear of it again. Most people find an app on a phone,
/// on a sofa or a train, and the next step is at a desk.
public enum SetupReminder: String, Sendable, CaseIterable {
    case hour, evening, morning

    /// The one notification there is: a later choice takes the place of an earlier one.
    public static let notificationID = "setup.reminder"
    /// Where its press leads, as the host of the app's own link.
    public static let route = "setup"

    public var title: String {
        switch self {
        case .hour: return Localized.text("In an hour")
        case .evening: return Localized.text("This evening")
        case .morning: return Localized.text("Tomorrow morning")
        }
    }

    public static var notificationTitle: String { Localized.text("Ready to connect your computer?") }

    public static var notificationBody: String {
        Localized.text("Open %@ on it. It takes a few minutes, once.", SetupHandoff.pageAddress)
    }

    public static var refusedTitle: String { Localized.text("Notifications are off") }

    public static var refusedDetail: String {
        Localized.text("Allow them for Tailscode in Settings to get the reminder.")
    }

    public static var openSettings: String { Localized.text("Open Settings") }

    /// What is worth offering at `now`. This evening is over, or an hour away anyway, once it is five o'clock.
    public static func offered(at now: Date, calendar: Calendar = .current) -> [SetupReminder] {
        allCases.filter { $0 != .evening || calendar.component(.hour, from: now) < 17 }
    }

    public func date(from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .hour:
            return now.addingTimeInterval(60 * 60)
        case .evening:
            return calendar.date(bySettingHour: 19, minute: 0, second: 0, of: now) ?? now.addingTimeInterval(60 * 60)
        case .morning:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(24 * 60 * 60)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
    }

    /// A moment as a person says it: "Today at 19:00", "Tomorrow at 9:00".
    static func spoken(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }
}
