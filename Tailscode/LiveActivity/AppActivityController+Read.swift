import Foundation
import MidgarCore
import TailscodeCore

/// A settled card goes when its conversation is read elsewhere: at a desk, from a listing's shared
/// read mark, or from the silent push a server sends when a chat is looked at on another device.
/// A turn still running keeps its card.
extension AppActivityController {
    static func observeReads() {
        for name in [SessionSeenStore.didSync, SessionSeenStore.didMark] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                _ in
                MainActor.assumeIsolated { shared.readSettled() }
            }
        }
    }

    func readSettled() {
        let marks = SessionSeenStore.values()
        guard !marks.isEmpty else { return }
        for (sessionID, entry) in entries {
            let shown = current(sessionID, entry)
            guard entry.retired || shown.isSettled, let endedAt = shown.endedAt,
                let mark = marks[sessionID],
                LiveActivityRead.isRead(endedAt: endedAt, markedAt: Date(timeIntervalSince1970: mark))
            else { continue }
            MidgarLog.info("Live Activity read elsewhere for \(sessionID)", category: .chat)
            seen(sessionID)
        }
    }

    func readElsewhere(_ sessionIDs: Set<String>) {
        guard !sessionIDs.isEmpty else { return }
        for sessionID in sessionIDs {
            guard let entry = entries[sessionID],
                entry.retired || current(sessionID, entry).isSettled
            else { continue }
            MidgarLog.info("Live Activity read elsewhere for \(sessionID)", category: .chat)
            seen(sessionID)
        }
    }
}
