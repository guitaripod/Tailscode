import Foundation

/// A turn's work as a row of beats, one for each step in the order the agent took them: what kind of work it was, how
/// it went, and how much of it there was. How long a step took is not told, because no reading of a turn knows it: a
/// server of Claude Code hands a whole turn over as one message with one clock. A turn of more steps than there is room
/// for has beats that each stand for a run of them, and wear the step of the run most worth reading.
public struct TurnPulse: Sendable, Equatable {
    public struct Beat: Sendable, Equatable, Identifiable {
        /// The id of the step the beat wears.
        public let id: String
        public let messageID: String
        /// The steps it stands for, from zero.
        public let steps: ClosedRange<Int>
        public let zone: NeuralZone
        public let tone: NeuralNodeTone
        /// The characters the agent wrote for the step and those that came back.
        public let size: Int
        /// `size` against the largest of the turn, `0...1` on a scale where a word and a whole file are both seen.
        public let reach: Double
        public let title: String
        /// The command, the path or the pattern, where the title does not say it already.
        public let detail: String?
        /// The lines a change wrote and took out: "+12 −3".
        public let tally: String?
        /// Which step of the turn it is, from one.
        public let ordinal: Int
    }

    public let turnID: String
    public let beats: [Beat]
    /// How many steps the turn has, told or folded.
    public let count: Int
    public let isRunning: Bool
    /// What the turn came to: "25 tools · +5 −2".
    public let summary: String
    public let duration: String?

    /// The most beats a row holds and still lets a finger find one.
    public static let limit = 40
    /// Reads `turn`, taking the words of a step `kept` already worded: what a command did is most of what a beat costs,
    /// and a running turn is read again for every step that lands. Nil for a turn that did no work.
    public static func read(_ turn: NeuralTurn, line: NeuralReading.Line, kept: TurnPulse? = nil) -> TurnPulse? {
        let steps = turn.steps
        guard !steps.isEmpty else { return nil }
        let running = turn.outcome == .running
        let sizes = steps.map(size)
        let largest = sizes.max() ?? 0
        let worded = kept?.turnID == turn.id
            ? Dictionary(kept?.beats.map { ($0.id, $0) } ?? [], uniquingKeysWith: { first, _ in first }) : [:]
        let count = min(limit, steps.count)
        let beats = (0..<count).map { slot -> Beat in
            let run = slot * steps.count / count...(slot + 1) * steps.count / count - 1
            let index = run.max { weight(steps[$0], sizes[$0]) < weight(steps[$1], sizes[$1]) } ?? run.lowerBound
            let step = steps[index]
            let tone = tone(of: step)
            let known = worded[step.id].flatMap { $0.tone == tone ? $0 : nil }
            let title = known?.title
                ?? (tone == .live ? NeuralHuman.presentTitle(for: step) : NeuralHuman.title(for: step))
            return Beat(
                id: step.id, messageID: step.messageID, steps: run, zone: step.zone, tone: tone, size: sizes[index],
                reach: largest > 0 ? (Double(sizes[index]) / Double(largest)).squareRoot() : 0, title: title,
                detail: known.map(\.detail) ?? detail(of: step, beside: title), tally: tally(of: step),
                ordinal: index + 1)
        }
        return TurnPulse(
            turnID: turn.id, beats: beats, count: steps.count, isRunning: running,
            summary: [line.count, line.tally].compactMap { $0 }.joined(separator: " · "), duration: line.duration)
    }

    /// What a step wrote and what it was answered: a thought or a note is as big as its words.
    static func size(of step: NeuralStep) -> Int {
        guard let call = step.call?.call else { return step.text.utf8.count }
        return max(0, NeuralStepCall.weight(of: call.input)) + (call.output?.utf8.count ?? 0)
    }

    private static func tally(of step: NeuralStep) -> String? {
        let parts = [("+", step.added ?? 0), ("\u{2212}", step.removed ?? 0)].filter { $0.1 > 0 }
        return parts.isEmpty ? nil : parts.map { "\($0.0)\($0.1)" }.joined(separator: " ")
    }

    private static func tone(of step: NeuralStep) -> NeuralNodeTone {
        step.isDetour ? .zone : NeuralNodes.tone(of: step.status)
    }

    /// What needs a person first, then what is still going, then what there is most of.
    private static func weight(_ step: NeuralStep, _ size: Int) -> Double {
        switch tone(of: step) {
        case .danger: return .greatestFiniteMagnitude
        case .attention: return 1e12
        case .live: return 1e11
        case .zone, .quiet: return Double(size)
        }
    }

    private static func detail(of step: NeuralStep, beside title: String) -> String? {
        let words = NeuralReadoutText.oneLine(NeuralReadoutText.firstLine(step.detail), limit: 120)
        guard !words.isEmpty, !NeuralHuman.says(title, argument: words) else { return nil }
        let isPath = words.hasPrefix("/") || words.hasPrefix("~/")
        return isPath && NeuralHuman.says(title, argument: (words as NSString).lastPathComponent) ? nil : words
    }
}
