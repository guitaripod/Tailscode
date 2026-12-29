import MidgarCore
import TailscodeCore
import UIKit
import UserNotifications

/// Says how a download ended, in the app when somebody is in it and in a notice when nobody is.
@MainActor
enum DownloadNotices {
    nonisolated static let field = "download"
    /// A file asked for to be shared that came this soon goes straight to the sheet: they are still there.
    private static let prompt: TimeInterval = 12
    private static var line: Task<Void, Never>?

    static func ended(_ record: DownloadRecord) {
        guard let words = DownloadWords.notice(record) else { return }
        guard UIApplication.shared.applicationState == .active else { return raise(record, words) }
        if record.phase == .done { Theme.Haptics.success() } else { Theme.Haptics.error() }
        if record.landing == .share, record.phase == .done, Date().timeIntervalSince(record.askedAt) < prompt,
            let presenter = DownloadDesk.front
        {
            return DownloadDesk.share(record, from: presenter)
        }
        guard !DownloadsViewController.isInView else { return }
        StudioNotices.shared.tell(
            "\(words.title) · \(record.phase == .done ? record.name : DownloadWords.failure(record.failure ?? .unreachable))",
            offer: offer(for: record))
    }

    private static func offer(for record: DownloadRecord) -> StudioOffer? {
        guard record.phase == .done else {
            return StudioOffer(title: Localized.text("Show")) { DownloadDesk.showAll() }
        }
        switch record.landing {
        case .photos: return nil
        case .files:
            return StudioOffer(title: Localized.text("Open")) {
                DownloadDesk.front.map { DownloadDesk.open(record, from: $0) }
            }
        case .share:
            return StudioOffer(title: Localized.text("Share")) {
                DownloadDesk.front.map { DownloadDesk.share(record, from: $0) }
            }
        }
    }

    private static func raise(_ record: DownloadRecord, _ words: (title: String, body: String)) {
        let content = UNMutableNotificationContent()
        content.title = words.title
        content.body = words.body
        content.sound = .default
        content.threadIdentifier = "downloads"
        let kind: DownloadNoticeKind =
            record.phase == .failed ? .stopped : record.landing == .photos ? .inPhotos : .here
        content.categoryIdentifier = kind.rawValue
        content.userInfo = [field: record.id]
        nonisolated(unsafe) let request = UNNotificationRequest(
            identifier: identifier(record.id), content: content, trigger: nil)
        let hold = DownloadCenter.awake("notice")
        let before = line
        line = Task {
            await before?.value
            do { try await UNUserNotificationCenter.current().add(request) } catch {
                MidgarLog.info("download \(record.id): no notice, \(error)", category: .downloads)
            }
            hold?.release()
        }
    }

    static func flush() async { await line?.value }

    private static func identifier(_ id: String) -> String { "download:\(id)" }

    static func lower(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids.map(identifier))
    }
}

/// A press on the notice that ended a download. The app may have been started by it.
struct DownloadPress: Sendable {
    private let id: String
    private let action: String

    init?(_ response: UNNotificationResponse) {
        guard let id = response.notification.request.content.userInfo[DownloadNotices.field] as? String else {
            return nil
        }
        self.id = id
        action = response.actionIdentifier
    }

    @MainActor
    func answer() {
        guard action != UNNotificationDismissActionIdentifier else { return }
        let center = DownloadCenter.shared
        if action == DownloadNoticeKind.again { center.resume(id) }
        DownloadsViewController.wish = switch action {
        case DownloadNoticeKind.open: .open(id)
        case DownloadNoticeKind.share: .share(id)
        default: nil
        }
        DownloadDesk.showAll()
    }
}
