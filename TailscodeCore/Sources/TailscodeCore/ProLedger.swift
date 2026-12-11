import Foundation

/// What this copy has done for the person, counted on the device and sent nowhere: how long their agents worked on turns
/// that finished well, and how many approvals and answers they gave from here. The Pro sheet reads it back as a receipt
/// (`ProPersonalDetails.receipt`), so the price is weighed against their own use and never against a claim.
public enum ProLedger: Sendable {
    nonisolated(unsafe) private static let defaults = UserDefaults.standard

    public static let workKey = "tailscode.ledger.agentSeconds"
    public static let decisionsKey = "tailscode.ledger.decisions"

    /// The most one turn adds, so a session left open over a weekend does not read as a weekend of work.
    public static let longestTurn: TimeInterval = 6 * 3_600

    public static var agentSeconds: TimeInterval { defaults.double(forKey: workKey) }

    public static var decisions: Int { defaults.integer(forKey: decisionsKey) }

    /// Adds a finished turn that ran for `seconds`.
    public static func recordTurn(seconds: TimeInterval) {
        guard seconds > 0 else { return }
        defaults.set(agentSeconds + min(seconds, longestTurn), forKey: workKey)
    }

    /// Adds one approval, denial or answer given from this copy.
    public static func recordDecision() {
        defaults.set(decisions + 1, forKey: decisionsKey)
    }
}

/// Times one conversation's turns for `ProLedger`: fed whether the agent runs on every state, it answers with the
/// seconds a turn took at the moment it stops. A turn already running when the conversation was opened counts from then.
public struct TurnClock: Sendable {
    private var began: Date?

    public init() {}

    public mutating func note(running: Bool, now: Date = Date()) -> TimeInterval? {
        if running {
            if began == nil { began = now }
            return nil
        }
        defer { began = nil }
        return began.map { now.timeIntervalSince($0) }
    }
}
