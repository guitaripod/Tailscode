import Foundation

/// Which steps of a turn answer the words in the step list's search field, remembered between keys.
///
/// A step answers with everything it printed, which over a long turn is megabytes, so nothing is
/// read twice: words typed further are looked for only among the steps the shorter words found, words
/// gone back to are remembered, and a step that arrives in a running turn is read by itself.
struct NeuralStepSearch: Sendable, Equatable {
    private struct Answer: Sendable {
        let needle: TextNeedle
        var hits: [Bool]
    }

    /// How many searches are remembered: a word typed, taken back and typed again.
    private static let remembered = 12

    /// Newest last.
    private var answers: [Answer] = []

    /// What is remembered never makes two lists different.
    static func == (lhs: NeuralStepSearch, rhs: NeuralStepSearch) -> Bool { true }

    mutating func forget() { answers = [] }

    /// Whether each step answers `query`, in the steps' order.
    mutating func hits(for query: String, steps: [NeuralStep], rows: [NeuralStepList.Row]) -> [Bool] {
        if let at = answers.lastIndex(where: { $0.needle.words == query }) {
            let held = answers.remove(at: at)
            answers.append(held)
            return held.hits
        }
        let needle = TextNeedle(query)
        let wider = answers.last { $0.needle.isIn(query) }?.hits
        var words = Words(needle)
        let hits = steps.indices.map { index in
            wider?[index] != false && words.answer(steps[index], row: rows[index])
        }
        answers.append(Answer(needle: needle, hits: hits))
        if answers.count > Self.remembered { answers.removeFirst() }
        return hits
    }

    /// Brings the newest search to a turn that moved on: the steps nothing changed in keep their
    /// answer and the others are read.
    mutating func carry(
        from oldSteps: [NeuralStep], _ oldRows: [NeuralStepList.Row],
        to steps: [NeuralStep], _ rows: [NeuralStepList.Row]
    ) {
        guard let newest = answers.last else { return }
        var words = Words(newest.needle)
        let hits = steps.indices.map { index in
            if index < oldSteps.count, index < newest.hits.count, oldRows[index] == rows[index],
                Self.saysTheSame(oldSteps[index], steps[index])
            {
                return newest.hits[index]
            }
            return words.answer(steps[index], row: rows[index])
        }
        answers = [Answer(needle: newest.needle, hits: hits)]
    }

    private static func saysTheSame(_ old: NeuralStep, _ new: NeuralStep) -> Bool {
        old.text == new.text && old.detail == new.detail && old.outputLines == new.outputLines
            && old.call?.call.output == new.call?.call.output
    }

    /// The reading of one search. The words the digest uses for a step (its zone, its status, its
    /// verdict) are the same few for every step of a turn, so each is looked in once.
    private struct Words {
        let needle: TextNeedle
        private var zones: [NeuralZone: Bool] = [:]
        private var statuses: [NeuralStatus: Bool] = [:]
        private var verdicts: [NeuralVerdict.Step: Bool] = [:]
        private var retried: Bool?

        init(_ needle: TextNeedle) { self.needle = needle }

        /// Whether a step answers: its title, its argument, the words of a thought or a note, the
        /// digest's words for it, and what it printed, the longest last.
        mutating func answer(_ step: NeuralStep, row: NeuralStepList.Row) -> Bool {
            if needle.isIn(row.title) || needle.isIn(row.argument) || needle.isIn(row.rawTitle)
                || needle.isIn(step.detail) || digestAnswers(step, row: row) || needle.isIn(step.text)
            {
                return true
            }
            return step.outputLines.contains(where: needle.isIn) || needle.isIn(step.call?.call.output ?? "")
        }

        private mutating func digestAnswers(_ step: NeuralStep, row: NeuralStepList.Row) -> Bool {
            let needle = needle
            func ask<Key: Hashable>(_ held: inout [Key: Bool], _ key: Key, _ said: () -> [String]) -> Bool {
                if let known = held[key] { return known }
                let answer = said().contains(where: needle.isIn)
                held[key] = answer
                return answer
            }
            if ask(&zones, step.zone, { [step.zone.label, step.zone.voiceLabel] }) { return true }
            if ask(&statuses, step.status, { [NeuralReading.statusWord(step.status)] }) { return true }
            if ask(&verdicts, row.verdict, { [row.verdict.word] }) { return true }
            guard case .retried = row.mark else { return false }
            let known = retried ?? needle.isIn(NeuralReading.retriedWord)
            retried = known
            return known
        }
    }
}
