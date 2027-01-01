import MidgarCore
import TailscodeCore
import UIKit
import UserNotifications

/// The one notification that brings somebody back to setup when they said they would be at their computer. It is asked
/// for by the person, goes once a machine is saved, and there is never more than one.
@MainActor
enum SetupReminderDesk {
    /// When the reminder that is set comes, or nil while none is.
    static func pending() async -> Date? {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let trigger = requests.first { $0.identifier == SetupReminder.notificationID }?.trigger
        return (trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
    }

    /// Sets the reminder and answers when it comes, or nil where notifications are not allowed.
    static func set(_ reminder: SetupReminder) async -> Date? {
        guard await NotificationManager.requestAuthorization(source: "setup reminder") else { return nil }
        let date = reminder.date(from: Date())
        let content = UNMutableNotificationContent()
        content.title = SetupReminder.notificationTitle
        content.body = SetupReminder.notificationBody
        content.sound = .default
        content.userInfo = ["route": SetupReminder.route]
        let moment = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let request = UNNotificationRequest(
            identifier: SetupReminder.notificationID, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: moment, repeats: false))
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            MidgarLog.error("setup reminder not set: \(error.localizedDescription)", category: .lifecycle)
            return nil
        }
        MidgarLog.info("setup reminder set: \(reminder.rawValue)", category: .lifecycle)
        return date
    }

    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [SetupReminder.notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [SetupReminder.notificationID])
    }

    /// Notifications are off for this app, which only the system's own settings can change.
    static func explainRefusal(over presenter: UIViewController) {
        let alert = UIAlertController(
            title: SetupReminder.refusedTitle, message: SetupReminder.refusedDetail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: FirstRunPlan.notNow, style: .cancel))
        alert.addAction(
            UIAlertAction(title: SetupReminder.openSettings, style: .default) { _ in
                NotificationManager.openSystemSettings()
            })
        presenter.present(alert, animated: true)
    }
}
