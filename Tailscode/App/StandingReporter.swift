import CodingAgentKit
import Foundation
import MidgarCore

/// Tells every server that pushes to this device which chats the app icon counts, so the push a
/// server sends when a chat is read at a desk sets the icon's number itself.
///
/// iOS applies a push's badge with no app to wake, while the app's own wake for a silent push is
/// rationed and often never comes: before this, a chat read at the desk left its number on the
/// icon until the app was next opened. A server that answers with chats it already knows were read
/// since their news gets them taken down here, which reports again.
@MainActor
enum StandingReporter {
    /// What each server last took, so an unchanged count is not sent again.
    private static var told: [URL: [String: Date]] = [:]
    /// Servers that cannot take a report (too old, or not pushing to this device), skipped until
    /// the device registers with them again.
    private static var unable: Set<URL> = []

    /// The device registered with this server again: it may have restarted, updated, or never
    /// heard, so the next count goes to it whatever it was last told.
    static func registered(_ baseURL: URL) {
        told[baseURL] = nil
        unable.remove(baseURL)
    }

    /// Hands `chats` to every server that pushes here and has not already got exactly this, and
    /// returns once each has answered or given up, so a background wake can wait for it.
    static func report(_ chats: [String: Date]) async {
        guard let token = PushRegistrar.activeToken else { return }
        let due = PushRegistrar.pushingBackends().filter { entry in
            let url = entry.profile.baseURL
            return !unable.contains(url) && told[url] != chats
        }
        guard !due.isEmpty else { return }
        let report = StandingNotices(
            token: token,
            chats: chats.sorted { $0.key < $1.key }.map { StandingNotices.Chat(id: $0.key, since: $0.value) })
        for entry in due { told[entry.profile.baseURL] = chats }
        let answers = await withTaskGroup(of: (URL, String, Result<StandingNotices.Answer?, Error>).self) {
            group in
            for entry in due {
                let backend = entry.backend
                let url = entry.profile.baseURL
                let name = entry.profile.name
                group.addTask {
                    do {
                        return (url, name, .success(try await backend.reportStandingNotices(report)))
                    } catch {
                        return (url, name, .failure(error))
                    }
                }
            }
            var all: [(URL, String, Result<StandingNotices.Answer?, Error>)] = []
            for await answer in group { all.append(answer) }
            return all
        }
        var stale = Set<String>()
        var took = 0
        for (url, name, result) in answers {
            switch result {
            case .success(let answer?):
                took += 1
                stale.formUnion(answer.withdraw)
            case .success(nil):
                unable.insert(url)
                MidgarLog.info("badge: \(name) cannot take the icon's count", category: .connection)
            case .failure(let error):
                told[url] = nil
                MidgarLog.error(
                    "badge: telling \(name) the icon's count failed: \(error.localizedDescription)",
                    category: .connection)
            }
        }
        if took > 0 {
            MidgarLog.info(
                "badge: told \(took) server(s) the icon counts \(chats.count) chat(s)", category: .connection)
        }
        guard !stale.isEmpty else { return }
        let taken = await NotificationManager.withdrawDelivered(sessionIDs: stale)
        MidgarLog.info(
            "badge: \(stale.count) chat(s) read elsewhere came off the count, \(taken) notice(s) taken down",
            category: .connection)
    }
}
