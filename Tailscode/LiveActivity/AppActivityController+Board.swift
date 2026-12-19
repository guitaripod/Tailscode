import ActivityKit
import Foundation
import MidgarCore
import TailscodeCore
import UIKit

/// Moving between a card for each chat and a board for each server, as the person chooses
/// (`LiveActivitySize.board`).
extension AppActivityController {
    /// Puts every standing card where the person's choice says it goes, saying what it said: each
    /// chat's own card onto its server's board, or each row onto a card of its own. iOS starts
    /// either only while the app is in front, which is where the choice is made and where the app
    /// comes forward to cards an earlier choice left.
    func restage() {
        guard UIApplication.shared.applicationState == .active else { return }
        let boards = LiveActivitySettings.size.isBoard
        let moving = entries.filter { sessionID, entry in
            !entry.retired && entry.activity.isRow != boards && pendingWork[sessionID] == nil
                && Self.isStanding(entry.platform)
        }
        guard !moving.isEmpty else { return }
        MidgarLog.info(
            "Live Activity moves \(moving.count) cards onto \(boards ? "boards" : "cards of their own")",
            category: .chat)
        for (sessionID, entry) in moving {
            let state = current(sessionID, entry)
            dismiss(sessionID, entry)
            let held = entry.activity.attributes
            let attributes = ChatActivityAttributes(
                sessionID: sessionID, sessionTitle: state.title ?? held.sessionTitle,
                serverName: held.serverName,
                profileID: held.profileID.flatMap { $0.hasPrefix("server:") ? nil : $0 })
            let request = CardRequest(
                attributes: attributes, content: Self.content(state),
                pushType: entry.onPushToken == nil ? nil : .token, row: boards)
            starting[sessionID] = Deferred()
            Task {
                await open(
                    sessionID, request, state: state, startedAt: state.startedAt,
                    onPushToken: entry.onPushToken, serverAlerts: entry.serverAlerts,
                    claim: entry.claim)
                if let endedAt = state.endedAt { scheduleRetirement(sessionID, settledAt: endedAt) }
            }
        }
    }

    /// The row's server does not push boards, so the board is this process's to keep for it, and
    /// its ending this process's to alert.
    func rowNotPushed(_ sessionID: String) {
        guard var entry = entries[sessionID], entry.serverAlerts else { return }
        entry.serverAlerts = false
        entries[sessionID] = entry
        MidgarLog.info("Live Activity row for \(sessionID) is kept here: its server pushes no boards", category: .chat)
    }
}
