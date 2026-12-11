import MidgarCore
import UserNotifications

/// Dresses a push the bridge sent, on the phone, in the phone's language.
///
/// A bridge writes the facts of a turn and the first of what it answered, in numbers and quotes;
/// the sentences around them, the face, the buttons the notice wears, how loudly it may interrupt
/// and the count on the app's icon are made here from the same code the app uses for the notices
/// it raises itself. A push the extension never gets to, or one it cannot read, is still the
/// bridge's own English alert, which is why that stays complete.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttemptContent: UNMutableNotificationContent?

    override init() {
        super.init()
        TailscodeLogging.configure()
    }

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        self.contentHandler = contentHandler
        bestAttemptContent = request.content.mutableCopy() as? UNMutableNotificationContent
        let applied = UsagePushPayload.apply(userInfo: request.content.userInfo)
        MidgarLog.info("nse: applied \(applied) usage snapshot(s)", category: .session)
        let read = Self.readElsewhere(request.content.userInfo)
        NoticeBadge.forget(chats: read)
        if let content = bestAttemptContent { dress(content, for: request) }
        let content = bestAttemptContent ?? request.content
        guard !read.isEmpty else {
            contentHandler(content)
            return
        }
        nonisolated(unsafe) let deliver = { contentHandler(content) }
        takeDown(read) { deliver() }
    }

    /// The chats the server says were read since it last alerted this device, carried on this push
    /// for the case the app never got to run on the push that said so.
    private static func readElsewhere(_ userInfo: [AnyHashable: Any]) -> Set<String> {
        let sessionID = userInfo["sessionID"] as? String
        let named = (userInfo["withdraw"] as? [Any])?.compactMap { $0 as? String } ?? []
        return Set(named.filter { !$0.isEmpty && $0 != sessionID })
    }

    /// Takes the notices about chats read elsewhere out of Notification Center before this push
    /// lands beside them.
    private func takeDown(_ read: Set<String>, then finish: @escaping @Sendable () -> Void) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let identifiers = delivered.filter {
                ($0.request.content.userInfo["sessionID"] as? String).map(read.contains) ?? false
            }.map(\.request.identifier)
            if !identifiers.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: identifiers)
                MidgarLog.info(
                    "nse: took down \(identifiers.count) notice(s) read elsewhere", category: .session)
            }
            finish()
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let bestAttemptContent {
            contentHandler(bestAttemptContent)
        }
    }

    private func dress(_ content: UNMutableNotificationContent, for request: UNNotificationRequest) {
        if let kind = NoticePushDresser.dress(content, identifier: request.identifier) {
            MidgarLog.info("nse: dressed a \(kind.rawValue) notice", category: .session)
        } else {
            MidgarLog.info(
                "nse: no notice in the push, leaving the bridge's own words", category: .session)
        }
    }
}
