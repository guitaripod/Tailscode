import ActivityKit
import Foundation

/// A chat's card as `AppActivityController` holds it: a Live Activity of its own, or a row on its
/// server's board (`BoardDeck`). Every read and write the controller makes goes through here, so
/// following a turn, settling it, reading it and taking it down are the same whichever the person
/// chose, and only where the card stands differs.
///
/// `@unchecked` because ActivityKit's handle is not declared `Sendable`, though its reads are made
/// from any thread by design.
struct CardHandle: @unchecked Sendable {
    typealias State = ChatActivityAttributes.ContentState

    let id: String
    let attributes: ChatActivityAttributes
    let activity: Activity<ChatActivityAttributes>?
    /// The board the row stands on, by `BoardDeck.key`.
    let board: String?

    init(_ activity: Activity<ChatActivityAttributes>) {
        id = activity.id
        attributes = activity.attributes
        self.activity = activity
        board = nil
    }

    init(row attributes: ChatActivityAttributes, board: String, boardID: String) {
        id = "\(boardID)/\(attributes.sessionID)"
        self.attributes = attributes
        activity = nil
        self.board = board
    }

    var isRow: Bool { board != nil }

    /// What the card shows, or nil for a row no longer on its board.
    var state: State? {
        if let activity { return activity.content.state }
        return board.flatMap { BoardDeck.shared.state($0, row: attributes.sessionID, boardID: boardID) }
    }

    /// Where the card stands: a row is its board's, and dismissed once it is off the board.
    var platform: ActivityState {
        if let activity { return activity.activityState }
        guard let board else { return .dismissed }
        return BoardDeck.shared.platform(board, row: attributes.sessionID, boardID: boardID)
    }

    var pushToken: String? {
        if let activity { return activity.pushToken.map(AppActivityController.hex) }
        return board.flatMap { BoardDeck.shared.token($0, boardID: boardID) }
    }

    private var boardID: String { String(id.dropLast(attributes.sessionID.count + 1)) }

    /// `progress` marks a write that only moves a working card on, which a row's board waits out
    /// (`BoardDeck`); a card of its own has waited already.
    func update(
        _ content: ActivityContent<State>, alert: AlertConfiguration?, timestamp: Date, progress: Bool = false
    ) async {
        if let activity {
            await activity.update(content, alertConfiguration: alert, timestamp: timestamp)
        } else if let board {
            await BoardDeck.shared.write(
                board, row: attributes.sessionID, boardID: boardID, state: content.state, alert: alert,
                timestamp: timestamp, progress: progress)
        }
    }

    /// Ends the card: a row leaves its board, which ends with its last row.
    func end(_ content: ActivityContent<State>?, dismissalPolicy: ActivityUIDismissalPolicy, timestamp: Date) async {
        if let activity {
            await activity.end(content, dismissalPolicy: dismissalPolicy, timestamp: timestamp)
        } else if let board {
            await BoardDeck.shared.remove(board, row: attributes.sessionID, boardID: boardID, timestamp: timestamp)
        }
    }

    /// What the card shows from now on, as it changes.
    func contents() -> AsyncStream<State> {
        if activity != nil {
            let card = self
            return AsyncStream { continuation in
                let pump = Task.detached {
                    guard let activity = card.activity else { return continuation.finish() }
                    for await content in activity.contentUpdates { continuation.yield(content.state) }
                    continuation.finish()
                }
                continuation.onTermination = { _ in pump.cancel() }
            }
        }
        guard let board else { return AsyncStream { $0.finish() } }
        return BoardDeck.shared.contents(board, row: attributes.sessionID, boardID: boardID)
    }

    func platforms() -> AsyncStream<ActivityState> {
        if activity != nil {
            let card = self
            return AsyncStream { continuation in
                let pump = Task.detached {
                    guard let activity = card.activity else { return continuation.finish() }
                    for await state in activity.activityStateUpdates { continuation.yield(state) }
                    continuation.finish()
                }
                continuation.onTermination = { _ in pump.cancel() }
            }
        }
        guard let board else { return AsyncStream { $0.finish() } }
        return BoardDeck.shared.platforms(board, row: attributes.sessionID, boardID: boardID)
    }

    /// The tokens a server reaches the card with, as hex; a row's is its board's, given at once
    /// when the board already has one.
    func tokens() -> AsyncStream<String> {
        if activity != nil {
            let card = self
            return AsyncStream { continuation in
                let pump = Task.detached {
                    guard let activity = card.activity else { return continuation.finish() }
                    for await token in activity.pushTokenUpdates {
                        continuation.yield(AppActivityController.hex(token))
                    }
                    continuation.finish()
                }
                continuation.onTermination = { _ in pump.cancel() }
            }
        }
        guard let board else { return AsyncStream { $0.finish() } }
        return BoardDeck.shared.tokens(board, boardID: boardID)
    }
}
