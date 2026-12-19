import ActivityKit
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore
import UIKit

extension AppActivityController {
    /// What the platform is asked for when a card is started: a card of its own, or a row on its
    /// server's board when the person follows their chats on boards.
    struct CardRequest: @unchecked Sendable {
        let attributes: ChatActivityAttributes
        let content: ActivityContent<State>
        let pushType: PushType?
        var row = false
    }

    enum Asked: @unchecked Sendable {
        case started(CardHandle)
        case disabled
        case refused(any Error)
    }

    nonisolated static func ask(_ request: CardRequest) -> Asked {
        if request.row {
            return BoardDeck.shared.add(
                request.attributes, state: request.content.state, push: request.pushType != nil)
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return .disabled }
        do {
            return .started(
                CardHandle(
                    try Activity.request(
                        attributes: request.attributes, content: request.content,
                        pushType: request.pushType)))
        } catch {
            return .refused(error)
        }
    }

    /// What ActivityKit says about one standing card, read together so the daemon is asked once.
    ///
    /// `@unchecked` because ActivityKit's handle is not declared `Sendable`, though its reads are
    /// made from any thread by design.
    struct Standing: @unchecked Sendable {
        let activity: CardHandle
        let sessionID: String
        let state: State
        let platform: ActivityState
        let pushToken: String?
    }

    struct Handles: Sendable {
        let activities: [CardHandle]

        func endAll() async {
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate, timestamp: Date())
            }
        }
    }

    struct Followed: Sendable {
        let cards: [(String, CardHandle)]

        func read() -> [(String, String, State?, ActivityState)] {
            cards.map { ($0.0, $0.1.id, $0.1.state, $0.1.platform) }
        }
    }

    /// Every card iOS lists, of their own and as rows on every board.
    nonisolated static func readStanding() -> [Standing] {
        let own = Activity<ChatActivityAttributes>.activities.compactMap { activity -> Standing? in
            let platform = activity.activityState
            guard platform != .dismissed else { return nil }
            return Standing(
                activity: CardHandle(activity), sessionID: activity.attributes.sessionID,
                state: activity.content.state, platform: platform,
                pushToken: activity.pushToken.map(hex))
        }
        let rows = BoardDeck.shared.standingRows().map { row in
            Standing(
                activity: row.handle, sessionID: row.handle.attributes.sessionID, state: row.state,
                platform: row.platform, pushToken: row.handle.pushToken)
        }
        return own + rows
    }

    /// Runs a read of ActivityKit off the main thread and says so when it was slow. Its reads are
    /// synchronous waits on a daemon that is not always up — in the first minute after a boot it
    /// is not — and the main thread is never allowed to be the one waiting.
    static func offMain<T: Sendable>(
        _ what: String, _ read: @escaping @Sendable () -> T
    ) async -> T {
        let began = Date()
        let value = await Task.detached(priority: .userInitiated, operation: read).value
        let took = Date().timeIntervalSince(began)
        if took > 1 {
            MidgarLog.info(
                "ActivityKit took \(Int(took * 1000)) ms to answer \(what)", category: .performance)
        }
        return value
    }

    /// The alert that opens the Dynamic Island on how the turn ended, when the person asked for it
    /// and somebody can be looking: never with the app in front, where the island is not shown for
    /// the app's own card, and never for a chat they muted. The title and body are what an Apple
    /// Watch shows; the island draws the card itself.
    func endingAlert(_ sessionID: String, _ state: State, _ entry: AppActivityEntry) -> AlertConfiguration? {
        let ending = LiveActivitySettings.ending
        guard ending.alerts, UIApplication.shared.applicationState != .active,
            !AppPreferences.noticeRules.isMuted(sessionID), !DeskHold.shared.atDeskLately
        else { return nil }
        let headline = LiveActivityHeadline.line(
            detail: state.detail.flatMap(LiveActivityDetail.init(rawValue:)),
            statusText: state.statusText, brief: state.brief, tool: nil, toolCount: state.toolCount,
            background: state.background ?? 0, settled: state.isSettled)
        let title = state.title ?? entry.activity.attributes.sessionTitle
        MidgarLog.info("Live Activity alerts its ending for \(sessionID) (\(ending.rawValue))", category: .chat)
        return AlertConfiguration(
            title: LocalizedStringResource(stringLiteral: title),
            body: LocalizedStringResource(stringLiteral: headline),
            sound: ending == .expandWithSound ? .default : .named(LiveActivityEnding.silentSound))
    }
}
