import ActivityKit
import Foundation
import MidgarCore
import TailscodeCore
import UIKit

/// What a card says aloud, and what is written on one that has settled.
extension AppActivityController {
    /// The work the settled card is about is over: nothing it left behind runs and nothing started
    /// again for the grace. This is what opens the island, once for each stretch of work; a card
    /// already read, back at work or waiting on an answer has nothing of it to say.
    func workSettled(sessionID: String, failed: Bool, length: TimeInterval) {
        guard isTracking(sessionID), var entry = entries[sessionID], !entry.endingAlerted else { return }
        let shown = latest(sessionID, entry)
        guard shown.isSettled, shown.phase != .approval,
            let alert = alert(for: .workSettled(failed: failed, length: length), sessionID, shown, entry)
        else { return }
        entry.endingAlerted = true
        entry.pushedAt = Date()
        entries[sessionID] = entry
        write(sessionID, entry.activity, shown, alert: alert)
    }

    /// Keeps the model's telling of the card's turn where the widget reads it, and writes the card
    /// again so it is drawn with it. The telling never rides in the state, which a server writes
    /// over while the phone sleeps; the same words again write nothing.
    func tell(_ sessionID: String, _ telling: LiveActivityTelling?) {
        let kept = LiveActivityTellings.telling(for: sessionID)
        guard telling.map({ !$0.says(kept) }) ?? (kept != nil) else { return }
        LiveActivityTellings.keep(telling, for: sessionID)
        guard starting[sessionID] == nil, isTracking(sessionID), var entry = entries[sessionID] else { return }
        var state = latest(sessionID, entry)
        state.toldAt = Date()
        entry.state = state
        entries[sessionID] = entry
        write(sessionID, entry.activity, state)
    }

    /// The alert that opens the Dynamic Island on `news`, when the person asked for it, their
    /// notification rules make it news and somebody can be looking: never with the app in front,
    /// where the island is not shown for the app's own card, never at a desk, and never for a card
    /// its server alerts itself. The title and body are what an Apple Watch shows; the island draws
    /// the card itself.
    func alert(
        for news: LiveActivityNews, _ sessionID: String, _ state: State, _ entry: AppActivityEntry
    ) -> AlertConfiguration? {
        let ending = LiveActivitySettings.ending
        guard ending.alerts, !entry.serverAlerts, UIApplication.shared.applicationState != .active,
            news.isHeard(by: AppPreferences.noticeRules, sessionID: sessionID),
            !DeskHold.shared.atDeskLately
        else { return nil }
        let headline = LiveActivityHeadline.line(
            detail: state.detail.flatMap(LiveActivityDetail.init(rawValue:)),
            statusText: state.statusText, brief: state.brief, tool: nil, toolCount: state.toolCount,
            background: state.background ?? 0, settled: state.isSettled)
        let title = state.title ?? entry.activity.attributes.sessionTitle
        MidgarLog.info("Live Activity alerts for \(sessionID): \(news) (\(ending.rawValue))", category: .chat)
        return AlertConfiguration(
            title: LocalizedStringResource(stringLiteral: title),
            body: LocalizedStringResource(stringLiteral: headline),
            sound: ending == .expandWithSound ? .default : .named(LiveActivityEnding.silentSound))
    }
}
