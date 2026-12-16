import CodingAgentKit
import Foundation

public enum ComposerPrediction {
    public static let longest = ComposerPredictionRules.longest
    public static let skip = ComposerPredictionRules.skip
    public static let systemPrompt = ComposerPredictionRules.systemPrompt
    nonisolated(unsafe) public static var isMuted = false

    public static func clean(_ raw: String?, assistant: String? = nil) -> String? {
        ComposerPredictionRules.clean(raw, assistant: assistant)
    }

    public static func isEcho(_ candidate: String, of assistant: String) -> Bool {
        ComposerPredictionRules.isEcho(candidate, of: assistant)
    }

    public static func settledTurn(in state: ConversationState) -> (turn: String, assistant: String)? {
        guard state.status != .running, state.compaction == nil, state.backgroundWork == nil,
            state.retry == nil, state.pendingPermissions.isEmpty, state.pendingQuestions.isEmpty,
            state.queue.isEmpty
        else { return nil }
        guard
            let last = state.messages.last(where: { message in
                message.role != .system && !message.reportsWorkBack && !message.isNote
            }),
            last.role == .assistant, !last.isStreaming, (last.error ?? "").isEmpty
        else { return nil }
        let answer = last.parts.compactMap { part -> String? in
            if case .text(let text) = part.kind { return text }
            return nil
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return nil }
        guard
            state.messages.contains(where: { message in
                message.role == .user && !message.isNote && !message.reportsWorkBack
            })
        else { return nil }
        return (last.id, answer)
    }
}

/// The ghosted next-prompt guess one prompt box carries: whether it may ask, the ask token that
/// keeps a late answer out of the wrong turn, the words it may show, and how accepting, typing,
/// dismissing or starting a turn clears them. Toolkit-free; clients draw and send.
public struct ComposerPredictionDesk: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case idle
        case asking(token: Int)
        case offered(String)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var session: String = ""
    private var turn: String = ""
    private var spentTurn: String = ""
    private var lastTurn: String = ""
    private var lastText: String?
    private var nextToken: Int = 0

    public init() {}

    public var suggestion: String? {
        if case .offered(let text) = phase { return text }
        return nil
    }

    public var isAsking: Bool {
        if case .asking = phase { return true }
        return false
    }

    public static func mayAsk(
        turnSettled: Bool, boxEmpty: Bool, hasDraft: Bool, waitingOnPerson: Bool, hasAnswer: Bool,
        inFront: Bool = true
    ) -> Bool {
        turnSettled && boxEmpty && !hasDraft && !waitingOnPerson && hasAnswer && inFront
    }

    public mutating func show(session: String) {
        guard session != self.session else { return }
        self.session = session
        reset()
    }

    public mutating func reset() {
        nextToken += 1
        phase = .idle
        turn = ""
        spentTurn = ""
        lastTurn = ""
        lastText = nil
    }

    @discardableResult
    public mutating func settled(
        turn: String, turnSettled: Bool = true, boxEmpty: Bool, hasDraft: Bool,
        waitingOnPerson: Bool, hasAnswer: Bool, inFront: Bool = true
    ) -> Int? {
        if self.turn == turn, phase != .idle { return nil }
        if spentTurn == turn { return nil }
        guard
            Self.mayAsk(
                turnSettled: turnSettled, boxEmpty: boxEmpty, hasDraft: hasDraft,
                waitingOnPerson: waitingOnPerson, hasAnswer: hasAnswer, inFront: inFront)
        else {
            if self.turn != turn, phase != .idle {
                nextToken += 1
                phase = .idle
            }
            return nil
        }
        nextToken += 1
        self.turn = turn
        if lastTurn != turn { lastTurn = ""; lastText = nil }
        phase = .asking(token: nextToken)
        return nextToken
    }

    @discardableResult
    public mutating func receive(_ raw: String?, assistant: String? = nil, token: Int) -> Bool {
        guard case .asking(let current) = phase, current == token else { return false }
        guard let text = ComposerPrediction.clean(raw, assistant: assistant) else {
            spentTurn = turn
            lastTurn = ""
            lastText = nil
            phase = .idle
            return false
        }
        lastTurn = turn
        lastText = text
        phase = .offered(text)
        return true
    }

    public mutating func accept() -> String? {
        guard case .offered(let text) = phase else { return nil }
        spentTurn = turn
        nextToken += 1
        phase = .idle
        return text
    }

    public mutating func dismiss() {
        if phase != .idle { spentTurn = turn }
        lastTurn = ""
        lastText = nil
        nextToken += 1
        phase = .idle
    }

    public mutating func cancelAsk() {
        guard case .asking = phase else { return }
        nextToken += 1
        phase = .idle
    }

    public mutating func boxChanged(hasWords: Bool) {
        if hasWords {
            guard phase != .idle else { return }
            nextToken += 1
            phase = .idle
        } else if phase == .idle, lastTurn == turn, let lastText {
            spentTurn = ""
            phase = .offered(lastText)
        }
    }

    public mutating func turnStarted() {
        spentTurn = turn
        turn = ""
        lastTurn = ""
        lastText = nil
        nextToken += 1
        phase = .idle
    }
}

extension ChatMessage {
    fileprivate var isNote: Bool {
        parts.contains { part in
            if case .note = part.kind { return true }
            return false
        }
    }
}
