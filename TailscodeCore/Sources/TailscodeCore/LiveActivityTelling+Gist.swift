import Foundation

/// The line a closed turn was told in, as its card keeps it.
extension LiveActivityTelling {
    /// A closed card's line as a card keeps it: nil for an outline, which no model wrote.
    public init?(_ line: NeuralGistLine?, keptAt: Date) {
        guard let line, line.isModelWritten else { return nil }
        let sentence = line.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return nil }
        self.init(title: line.title, sentence: sentence, keptAt: keptAt)
    }
}
