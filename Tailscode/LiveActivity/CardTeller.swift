import CodingAgentKit
import Foundation
import TailscodeCore

/// Has the turn a large card follows told in short by the person's own model, and hands the
/// telling to the card. A card standing on the Lock Screen is a surface showing its turn, so it
/// asks `NeuralGistDesk` as a chat's closed card does, under the same key, and a turn told for one
/// is told for both. It asks only while a model is filed and the person chose the large card, the
/// one size with room for the words, and only from a process that is following the turn; while the
/// phone sleeps the card keeps the last telling it was given.
@MainActor
final class CardTeller {
    static let shared = CardTeller()

    /// The turn a conversation's card follows, and when the desk was last shown it.
    private struct Followed {
        var key: String
        var shownAt: Date
        var settled: Bool
    }

    private var followed: [String: Followed] = [:]
    private var reading: [String: Task<Void, Never>] = [:]
    private var observer: NSObjectProtocol?

    /// How often a running turn is read again for the desk. The desk tells a running turn again
    /// only after it grew by six steps and never within twenty seconds, so reading it more often
    /// buys nothing.
    static let showEvery: TimeInterval = 5

    private init() {}

    /// The conversation's card shows this state of its turn. Reading the turn walks its steps, so
    /// it is done away from the main thread, once every `showEvery` while the turn runs and once
    /// when it settles, which is when its sentence changes tense.
    func show(sessionID: String, state: ConversationState, settled: Bool) {
        guard LiveActivitySettings.size == .large, NeuralGistDesk.shared.teller != nil else {
            if followed.removeValue(forKey: sessionID) != nil {
                AppActivityController.shared.tell(sessionID, nil)
            }
            return
        }
        listen()
        let now = Date()
        if let last = followed[sessionID], last.settled == settled,
            settled || now.timeIntervalSince(last.shownAt) < Self.showEvery
        {
            return
        }
        if reading[sessionID] != nil, !settled { return }
        let messages = state.messages
        reading[sessionID]?.cancel()
        reading[sessionID] = Task { @MainActor [weak self] in
            let turn = await Task.detached(priority: .utility) {
                Self.want(messages: messages, settled: settled)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.reading[sessionID] = nil
            guard let turn else { return }
            self.follow(sessionID, key: turn, at: now, settled: settled)
        }
    }

    /// Shows the desk the conversation's last turn, with what it was asked and, once it ended, how
    /// it answered, and names the turn. Nil for a conversation with no turn yet.
    nonisolated private static func want(messages: [ChatMessage], settled: Bool) -> String? {
        let start = messages.lastIndex { $0.role == .user }.map { $0 + 1 } ?? 0
        let tail = Array(messages[start...])
        guard let turn = NeuralTurns.partition(messages: tail, running: !settled).last else { return nil }
        let model = NeuralBrainModel(turn: turn)
        let prompt = start > 0 ? messages[start - 1].text : ""
        let answer = settled ? answerText(turn, in: tail) : ""
        NeuralGistDesk.shared.want(
            key: turn.id, model: model, answer: answer.isEmpty ? nil : answer,
            prompt: prompt.isEmpty ? nil : prompt, bringsWords: true)
        return turn.id
    }

    /// The turn's answer, the trailing words after its last step, read the way a chat's card
    /// reads it.
    nonisolated private static func answerText(_ turn: NeuralTurn, in messages: [ChatMessage]) -> String {
        let wanted = Set(turn.answerPartIDs)
        guard !wanted.isEmpty else { return "" }
        var words: [String] = []
        for message in messages where message.role == .assistant {
            for part in message.parts {
                guard wanted.contains("\(message.id):\(part.id)"), case .text(let text) = part.kind else {
                    continue
                }
                words.append(text)
            }
        }
        return words.joined(separator: "\n")
    }

    /// Notes the turn the card now follows: a new turn takes the last one's telling off the card
    /// at once, and whatever the desk already holds for this one goes on it.
    private func follow(_ sessionID: String, key: String, at: Date, settled: Bool) {
        let before = followed[sessionID]
        followed[sessionID] = Followed(key: key, shownAt: at, settled: settled)
        if let before, before.key != key {
            AppActivityController.shared.tell(sessionID, nil)
        }
        deliver(sessionID)
    }

    private func deliver(_ sessionID: String) {
        guard let key = followed[sessionID]?.key else { return }
        guard AppActivityController.shared.follows(sessionID) else {
            followed[sessionID] = nil
            return
        }
        let line = NeuralGistDesk.shared.line(for: key)
        AppActivityController.shared.tell(sessionID, LiveActivityTelling(line, keptAt: Date()))
    }

    /// A telling arrived, changed or went. A change about every turn is the model or the switch
    /// changing, and a card nobody here follows any more loses a telling no model of the person's
    /// stands behind.
    private func changed(_ key: String?) {
        for (sessionID, turn) in followed where key == nil || turn.key == key {
            deliver(sessionID)
        }
        guard key == nil, NeuralGistDesk.shared.teller == nil else { return }
        for sessionID in LiveActivityTellings.sessionIDs where followed[sessionID] == nil {
            AppActivityController.shared.tell(sessionID, nil)
        }
    }

    private func listen() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NeuralGistDesk.didChange, object: nil, queue: .main
        ) { [weak self] note in
            let key = NeuralGistDesk.changedKey(note)
            MainActor.assumeIsolated { self?.changed(key) }
        }
    }
}
