import CodingAgentKit
import Foundation

/// What a turn's Live Activity is saying, named rather than written.
///
/// The card on the Lock Screen and in the Dynamic Island is drawn from whatever reached it last:
/// an update this device made, or a push the server sent while the phone sat in a pocket. A server
/// speaks no language but its own, so the card carries which thing it is saying and the widget
/// writes the words in the reader's language. tailscode-server stamps these same raw values, which
/// makes them a wire contract: a case may be added, never renamed. A card with no key at all —
/// written before the key existed — is drawn from the sentence its sender wrote instead.
public enum LiveActivityDetail: String, Sendable, CaseIterable {
    case thinking
    case writing
    case tool
    case compacting
    case question
    case approval
    case finished
    case answerless
    case failed
    case noResponse
    case sendFailed
    case interrupted
    case cancelled
    case lost

    /// The coarse phase the card's content state carries beside the detail — the vocabulary an
    /// activity started by an older process decodes, and so the only one a server may rely on.
    public var phase: String {
        switch self {
        case .thinking: return "thinking"
        case .writing: return "responding"
        case .tool, .compacting: return "tool"
        case .question, .approval: return "approval"
        case .finished, .answerless, .cancelled, .lost: return "done"
        case .failed, .noResponse, .sendFailed, .interrupted: return "error"
        }
    }

    /// Whether the turn is standing still until the person answers it. Such a card outranks every
    /// other, live or settled, because it is the only one that is waiting on somebody.
    public var wantsYou: Bool { self == .question || self == .approval }

    /// The one line under the conversation's name.
    ///
    /// A finished turn is counted rather than timed: the card draws how long it ran beside this
    /// line, and how long ago it ended under it, so the sentence carries only what neither clock
    /// can — how much work it did, and whether the machine is still doing some for it.
    public func line(tool: String?, toolCount: Int = 0, background: Int = 0) -> String {
        switch self {
        case .thinking: return Localized.text("Thinking…")
        case .writing: return Localized.text("Writing…")
        case .tool:
            guard let tool, !tool.isEmpty else { return Localized.text("Running tool") }
            return Localized.text("Running %@", tool)
        case .compacting: return Localized.text("Compacting…")
        case .question: return Localized.text("Waiting for your answer")
        case .approval: return Localized.text("Awaiting your approval")
        case .finished:
            var parts = [Localized.text("Done")]
            if toolCount > 0 { parts.append(Localized.text("%lld tools", toolCount)) }
            if background > 0 { parts.append(Localized.text("%lld tasks still running", background)) }
            return parts.joined(separator: " · ")
        case .answerless: return Localized.text("Nothing came back")
        case .failed: return Localized.text("Something went wrong")
        case .noResponse: return Localized.text("No response")
        case .sendFailed: return Localized.text("Couldn't send")
        case .interrupted: return Localized.text("The server stopped mid-answer")
        case .cancelled: return Localized.text("Cancelled")
        case .lost: return Localized.text("Open the chat to see how it ended")
        }
    }

    /// The face the card wears, from the same vocabulary every other surface draws: a running
    /// shell wears the terminal on the Lock Screen exactly as it does in the transcript, and an
    /// ending wears the face its notification does.
    public func face(tool: String?) -> LiveActivityFace {
        switch self {
        case .thinking: return LiveActivityFace(ActivityKind.thinking.icon)
        case .writing: return LiveActivityFace(ActivityKind.writing.icon)
        case .tool:
            guard let tool, !tool.isEmpty else {
                return LiveActivityFace(symbol: "wrench.and.screwdriver", tone: .live)
            }
            let kind = ToolKindMemo.kind(ofToolNamed: tool)
            return LiveActivityFace(symbol: ActivityKind.symbol(forTool: kind), tone: .live)
        case .compacting: return LiveActivityFace(ActivityKind.compacting.icon)
        case .question: return LiveActivityFace(ActivityKind.needsAnswer.icon)
        case .approval: return LiveActivityFace(ActivityKind.needsApproval.icon)
        case .finished: return LiveActivityFace(symbol: AlertFace.turnEnded.symbol, tone: .live)
        case .answerless:
            return LiveActivityFace(symbol: AnswerlessTurn.symbol, tone: AnswerlessTurn.tone)
        case .failed, .noResponse, .sendFailed:
            return LiveActivityFace(symbol: AlertFace.turnFailed.symbol, tone: .danger)
        case .interrupted:
            return LiveActivityFace(ActivityIcon.cutOff)
        case .cancelled: return LiveActivityFace(ActivityIcon.stopped)
        case .lost: return LiveActivityFace(symbol: "questionmark.circle", tone: .quiet)
        }
    }

    /// Which card the Dynamic Island shows, and which leads the Lock Screen, when a person is
    /// following several conversations at once: whatever is waiting on them, then whatever is
    /// still moving, then what went wrong, and only then what simply finished.
    public var relevance: Double {
        switch self {
        case .question, .approval: return 100
        case .thinking, .writing, .tool, .compacting: return 50
        case .answerless, .failed, .noResponse, .sendFailed, .interrupted: return 20
        case .finished, .cancelled, .lost: return 10
        }
    }
}

/// A card's symbol and the meaning its colour comes from.
public struct LiveActivityFace: Sendable, Equatable {
    public let symbol: String
    public let tone: ActivityTone

    public init(symbol: String, tone: ActivityTone) {
        self.symbol = symbol
        self.tone = tone
    }

    public init(_ icon: ActivityIcon) {
        self.init(symbol: icon.symbol, tone: icon.tone)
    }
}

/// How long a turn that has ended keeps its card.
///
/// An ending is news until it has been read, so the card stays exactly where the turn left it —
/// in the Dynamic Island and on the Lock Screen — rather than vanishing the moment the work stops.
/// Opening the conversation, here or on another device that shares its read mark, reads it; the
/// conversation's next turn takes the same card back; and a card nobody came for leaves the
/// Dynamic Island after `island` and the Lock Screen after `lockScreen`, which is the platform's
/// own ceiling for a card that has ended. tailscode-server keeps the same two clocks for the
/// pushes it sends while the phone is asleep.
public enum LiveActivityLinger {
    public static let island: TimeInterval = 60 * 60
    public static let lockScreen: TimeInterval = 4 * 60 * 60

    public static func islandEnds(settledAt: Date) -> Date {
        settledAt.addingTimeInterval(island)
    }

    public static func lockScreenEnds(settledAt: Date) -> Date {
        settledAt.addingTimeInterval(lockScreen)
    }
}

/// Whether a settled card has been read somewhere else.
///
/// A read mark is stamped in whole seconds on the server's clock, so a look taken as the turn
/// ended can land a fraction of a second before the recorded ending. A mark from clearly before
/// the ending belongs to an earlier look and cannot take the ending down.
public enum LiveActivityRead {
    public static let margin: TimeInterval = 1

    public static func isRead(endedAt: Date, markedAt: Date) -> Bool {
        markedAt >= endedAt.addingTimeInterval(-margin)
    }
}
