import Foundation

/// What a card may open the Dynamic Island for. Everything else a card is told moves it in silence:
/// an alert lights the phone, so it is kept for what the person would be notified of, by the same
/// rules. tailscode-server's `CardNews` mirrors it for the cards it pushes.
public enum LiveActivityNews: Sendable, Equatable {
    /// The turn stopped until the person answers.
    case asks
    /// A turn closed, whatever it left running.
    case turnClosed(failed: Bool, length: TimeInterval)
    /// The stretch of work is over (`WorkSettle`): nothing running, carried or queued for the grace.
    case workSettled(failed: Bool, length: TimeInterval)

    public func isHeard(by rules: NoticeRules, sessionID: String) -> Bool {
        switch self {
        case .asks:
            return rules.admitsAsk(sessionID: sessionID) && !rules.isMuted(sessionID)
        case .turnClosed(let failed, let length):
            return rules.finish == .everyTurn
                && rules.admits(failed: failed, length: length, sessionID: sessionID)
        case .workSettled(let failed, let length):
            return rules.finish != .everyTurn
                && rules.admits(failed: failed, length: length, sessionID: sessionID)
        }
    }
}
