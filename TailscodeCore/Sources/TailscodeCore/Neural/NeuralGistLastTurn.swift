import CodingAgentKit
import Foundation

/// A conversation's last turn as a surface that is not its chat shows it to `NeuralGistDesk`: the
/// Live Activity's large card and an agent's peek. Both read the turn the same way a chat's own
/// card does, with what it was asked and, once it ended, how it answered, so a turn told for one
/// is told for all of them under the same key.
public enum NeuralGistLastTurn {
    /// Shows the desk the conversation's last turn and names it. Reading the turn walks its steps,
    /// so a caller does this off the main thread. Nil for a conversation with no turn yet.
    /// - Parameter staysHere: the chat is one this computer only watches, whose turns no model elsewhere tells.
    @discardableResult
    public static func want(
        messages: [ChatMessage], settled: Bool, staysHere: Bool = false, desk: NeuralGistDesk = .shared
    ) -> String? {
        let start = messages.lastIndex { $0.role == .user }.map { $0 + 1 } ?? 0
        let tail = Array(messages[start...])
        guard let turn = NeuralTurns.partition(messages: tail, running: !settled).last else { return nil }
        let model = NeuralBrainModel(turn: turn)
        let prompt = start > 0 ? messages[start - 1].text : ""
        let answer = settled ? answerText(turn, in: tail) : ""
        desk.want(
            key: turn.id, model: model, answer: answer.isEmpty ? nil : answer,
            prompt: prompt.isEmpty ? nil : prompt, bringsWords: true, staysHere: staysHere)
        return turn.id
    }

    /// The turn's answer, the trailing words after its last step, read the way a chat's card
    /// reads it.
    static func answerText(_ turn: NeuralTurn, in messages: [ChatMessage]) -> String {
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
}
