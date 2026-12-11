import Foundation
import TailscodeCore
import UserNotifications

/// One local notification a week before the App Store charges for the yearly plan, saying what `ProNotice` says on Home,
/// for a person who would not open the app that week. It is set again whenever the standing is read and withdrawn when no
/// charge is coming, and it only exists where notifications are already allowed: nothing here asks for them.
enum ProChargeReminder {
    static let identifier = "pro.charge"

    /// - Parameter price: the yearly plan's price as the store shows it, once it has answered.
    static func schedule(for standing: ProPlans.Standing, price: String?, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard let charge = standing.nextCharge else { return }
        let wait = charge.addingTimeInterval(-ProNotice.lead).timeIntervalSince(now)
        guard wait > 0 else { return }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        let notice: ProNotice =
            standing.ownsForGood ? .owned(nextCharge: charge) : .renewal(on: charge, payment: standing.paymentInForce + 1)
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body(price: price)
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }
}
