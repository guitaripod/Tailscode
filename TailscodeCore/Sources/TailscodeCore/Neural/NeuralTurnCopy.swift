import Foundation

/// What a Megatron puts on the pasteboard when its card is asked for the turn: the words the card
/// itself reads, and the steps as one line each, so a report, a review or a bug can quote a turn
/// without the transcript.
public enum NeuralTurnCopy {
    /// How much of a step's command, path or words one line keeps.
    public static let maximumSubjectCharacters = 140

    /// The turn in short, then the numbers the card carries beside it.
    public static func inShort(of card: NeuralBrainCard) -> String {
        let line = card.thirdLine(fittingChars: Int.max)
        let facts = card.headline.pieces.map(\.text)
        return ([line] + facts).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// One line per step: its number, what it did, and what it ran or said cut to one line. A step
    /// that failed or waits on the person says so at the end.
    public static func steps(of turn: NeuralTurn) -> String {
        turn.steps.map { step in
            let subject = subjectLine(of: step)
            let words = subject.isEmpty ? "" : " \u{2014} " + subject
            let mark = step.status == .ok ? "" : " \u{00B7} " + NeuralReading.statusWord(step.status)
            return "\(step.index + 1). \(NeuralReading.title(of: step))\(words)\(mark)"
        }.joined(separator: "\n")
    }

    private static func subjectLine(of step: NeuralStep) -> String {
        let subject = NeuralBrowse.subjectText(of: step)
        guard let first = subject.split(separator: "\n").first.map(String.init) else { return "" }
        let trimmed = first.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > maximumSubjectCharacters else { return trimmed }
        return String(trimmed.prefix(maximumSubjectCharacters - 1)) + "\u{2026}"
    }
}
