import CodingAgentKit
import Foundation

/// The two times a chat's row can say, as they stand at one instant.
///
/// The one a person scans a list by is how long the agent has worked in the chat, every turn of it
/// added together (`AgentSession.timeWorked(asOf:)`), so it holds the column at the end of the row and
/// counts on while a turn runs. When the chat last moved is said among the row's words, and only at
/// rest: a chat at work is moving now. A server that does not count the work leaves the column to the
/// second one, said as an age ("3h ago"), so no figure in the column can be taken for the other.
public struct SessionRowTime: Hashable, Sendable {
    /// How long the agent has worked, nil when the server does not say or nothing was ever asked.
    public let worked: String?
    /// ``worked`` in whole words, for a screen reader and a tooltip.
    let workedSeconds: TimeInterval?
    /// How long ago the chat last moved: "3h ago".
    public let moved: String

    /// - Parameter reference: this device's now while the chat's server is answering, and the moment it
    ///   was last heard from once it is not. Two clocks that disagree clamp at zero.
    public init(_ session: AgentSession, asOf reference: Date) {
        let seconds = session.timeWorked(asOf: reference).flatMap { $0 < 1 && session.turnStartedAt == nil ? nil : $0 }
        workedSeconds = seconds.map { $0 < 60 ? $0.rounded(.down) : ($0 / 60).rounded(.down) * 60 }
        worked = seconds.map(Elapsed.brief)
        moved = Elapsed.ago(session.updatedAt, asOf: reference)
    }

    /// A chat known by its last date alone, such as a bookmark on this device.
    public init(movedAt date: Date, asOf now: Date = Date()) {
        worked = nil
        workedSeconds = nil
        moved = Elapsed.ago(date, asOf: now)
    }

    /// What the column at the row's end says.
    public var figure: String { worked ?? moved }

    /// When a chat at rest last moved, unless the column says that already.
    public func movedBeside(atWork: Bool) -> String? { atWork || worked == nil ? nil : moved }

    /// "worked 1 hour 5 minutes", nil when the column says something else.
    public var spoken: String? { workedSeconds.map { Localized.text("worked %@", Elapsed.spoken($0)) } }
}
