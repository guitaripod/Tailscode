import Foundation

/// The face an open chat wears in its header: what its turn is doing while one runs, a finish from
/// the moment a turn ends well until the next one starts, a failure until then when it ends badly,
/// a doze while its server is away, and a face at rest otherwise. A client keeps one for each open
/// chat, reads every status into it, and shows `icon` and `settled`, with `finishedAt` so the face
/// celebrates only a finish it has just seen.
public struct ChatHeaderFace: Sendable, Equatable {
    public private(set) var icon: ActivityIcon?
    public private(set) var settled = false
    public private(set) var finishedAt: Date?
    private var busy = false

    public init() {}

    /// Reads the chat's status at `now`.
    public mutating func read(_ facts: StatusFacts, now: Date) {
        settled = false
        switch facts.phase {
        case .idle:
            if busy {
                icon = .finished
                finishedAt = now
            } else if icon != .finished, icon != .failed {
                icon = nil
            }
            busy = false
        case .failed:
            icon = .failed
            finishedAt = nil
            busy = false
        case .offline:
            icon = nil
            settled = true
            busy = false
        case .connecting:
            if !busy { icon = nil }
        case .working, .background, .stalled, .compacting, .awaitingApproval, .awaitingAnswer, .reconnecting:
            icon = facts.activity?.icon ?? ActivityKind.working.icon
            finishedAt = nil
            busy = true
        }
    }
}
