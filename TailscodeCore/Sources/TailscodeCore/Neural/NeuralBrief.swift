import Foundation

/// A turn as the page a phone opens for it says it: what it came to so far, in the order a person
/// asks. What is changed, what was checked and what went wrong are read while the turn runs and
/// not only once it is over, each error with the line that names it and whether the agent got past
/// it, and every stage of the telling says how long it took and can be opened on what the agent
/// said there. Nothing in it is written by a model save the telling's own words, and nothing is
/// guessed.
public struct NeuralBrief: Sendable, Equatable {
    /// A figure at the head of the page, which goes to the part of the page it counts.
    public struct Fact: Sendable, Equatable {
        public enum Kind: String, Sendable, CaseIterable {
            case changed
            case checks
            case errors
        }

        public let kind: Kind
        /// "12", or "2/3" for checks of which one did not pass.
        public let figure: String
        /// What the figure counts: "Files changed".
        public let label: String
        /// "+612 \u{2212}48", "2 fixed"; nil when the figure says it all.
        public let detail: String?
        public let tone: NeuralTone
    }

    /// An error a step hit, and what became of it.
    public struct Trouble: Identifiable, Sendable, Equatable {
        public var id: String { stepID }
        public let stepID: String
        /// One-based place in the turn.
        public let number: Int
        /// "Ran the tests".
        public let title: String
        /// The line of its output that names the error; empty when it printed nothing.
        public let line: String
        public let verdict: NeuralVerdict.Step

        /// Whether it is still in the way: the turn failed on it, or is on it now.
        public var isOpen: Bool { verdict == .failed || verdict == .tryingAgain }
    }

    /// A stage of the telling, with the time it took.
    public struct Stage: Identifiable, Sendable, Equatable {
        public let row: NeuralGistPane.Row
        /// What it says. A stage named after the agent's own words, which a narrow row cuts short,
        /// has the whole first sentence of them here.
        public let title: String
        /// "12m 4s"; nil where the steps carry no clock, and for the stage the turn is in, whose
        /// time is still running.
        public let took: String?

        public var id: String { row.id }

        /// "12m 4s \u{00B7} 69 steps \u{00B7} 2 errors \u{00B7} +612 \u{2212}48".
        public var facts: String {
            [took, row.stepsWords, row.detourWords, row.failedWords, row.tally].compactMap { $0 }
                .joined(separator: " \u{00B7} ")
        }
    }

    /// One thing in an opened stage: what the agent said, or the work it did until it spoke again.
    public struct Moment: Identifiable, Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case said
            case work
        }

        public let id: String
        public let stepID: String
        public let kind: Kind
        public let text: String
        /// What the work changed and the errors it hit, in the quiet ink.
        public let detail: String?
    }

    public let facts: [Fact]
    public let stages: [Stage]
    public let changes: [NeuralAccount.Change]
    public let checks: [NeuralAccount.Check]
    /// The errors, the ones still in the way first and then the newest.
    public let troubles: [Trouble]

    public static let none = NeuralBrief(facts: [], stages: [], changes: [], checks: [], troubles: [])

    public static func make(model: NeuralBrainModel, pane: NeuralGistPane?) -> NeuralBrief {
        let steps = model.steps
        guard !steps.isEmpty else { return .none }
        let readings = model.verdicts
        let titles = NeuralHuman.titles(for: steps)
        let result = NeuralAccount.makeResult(
            steps: steps, readings: readings, titles: titles, answer: nil, outcome: .running)
        let troubles = steps.indices.compactMap { index -> Trouble? in
            let verdict = readings.steps[index].verdict
            guard verdict.isError else { return nil }
            return Trouble(
                stepID: steps[index].id, number: index + 1, title: titles[index].text,
                line: NeuralReadoutText.oneLine(NeuralReadoutBuilder.errorLine(of: steps[index]), limit: 200),
                verdict: verdict)
        }
        let open = troubles.filter(\.isOpen)
        let account = model.account()
        return NeuralBrief(
            facts: facts(result: result, troubles: troubles, open: open.count),
            stages: stages(pane: pane, steps: steps, account: account),
            changes: result.changes, checks: result.checks,
            troubles: open.reversed() + troubles.filter { !$0.isOpen }.reversed())
    }

    private static func facts(result: NeuralAccount.Result, troubles: [Trouble], open: Int) -> [Fact] {
        var facts: [Fact] = []
        if !result.changes.isEmpty {
            facts.append(
                Fact(
                    kind: .changed, figure: String(result.changes.count), label: Localized.text("Files changed"),
                    detail: result.tally, tone: .live))
        }
        if !result.checks.isEmpty {
            let passed = result.checks.filter { $0.verdict == .done || $0.verdict == .fixed }.count
            let failed = result.checks.contains { $0.verdict == .failed || $0.verdict == .tryingAgain }
            let total = result.checks.count
            facts.append(
                Fact(
                    kind: .checks, figure: passed == total ? String(total) : "\(passed)/\(total)",
                    label: Localized.text("Checks"), detail: passed > 0 ? Localized.text("passed") : nil,
                    tone: failed ? .danger : .quiet))
        }
        if !troubles.isEmpty {
            let fixed = troubles.filter { $0.verdict == .fixed }.count
            facts.append(
                Fact(
                    kind: .errors, figure: String(troubles.count), label: Localized.text("Errors"),
                    detail: fixed > 0 ? Localized.text("%lld fixed", fixed) : nil,
                    tone: open > 0 ? .danger : .quiet))
        }
        return facts
    }

    private static func stages(pane: NeuralGistPane?, steps: [NeuralStep], account: NeuralAccount) -> [Stage] {
        guard let pane, !pane.isWriting else { return [] }
        return pane.rows.enumerated().map { place, row in
            let began = steps.indices.contains(row.from - 1) ? steps[row.from - 1].at : nil
            let after = place + 1 < pane.rows.count ? pane.rows[place + 1].from - 1 : nil
            let next = after.map { steps.indices.contains($0) ? steps[$0].at : nil } ?? account.header.endedAt
            var took: String?
            if row.mark != .now, let began, let next, next.timeIntervalSince(began) >= 1 {
                took = Elapsed.running(next.timeIntervalSince(began))
            }
            return Stage(row: row, title: title(of: row, in: account), took: took)
        }
    }

    private static func title(of row: NeuralGistPane.Row, in account: NeuralAccount) -> String {
        guard row.says.hasSuffix("\u{2026}") else { return row.says }
        let stem = row.says.dropLast().trimmingCharacters(in: .whitespaces)
        let said = moments(of: account, in: row.numbers).first { $0.kind == .said && $0.text.hasPrefix(stem) }
        guard !stem.isEmpty, let said else { return row.says }
        return said.text.prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
    }

    /// What an opened stage holds: everything said and done in it, less a note that only repeats
    /// the stage's own title above it.
    public static func moments(of account: NeuralAccount, in stage: Stage) -> [Moment] {
        moments(of: account, in: stage.row.numbers).filter {
            $0.kind == .work || bare($0.text) != bare(stage.title)
        }
    }

    private static func bare(_ words: String) -> String {
        words.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    /// What the agent said and did over a run of steps, one-based; the whole turn for nil. Its
    /// thinking is left out, and so is the step in flight of a running turn, which the page shows
    /// by itself.
    public static func moments(of account: NeuralAccount, in numbers: ClosedRange<Int>?) -> [Moment] {
        account.story.compactMap { item in
            switch item {
            case .said(let said):
                guard numbers?.contains(said.number) ?? true else { return nil }
                return Moment(id: said.id, stepID: said.stepID, kind: .said, text: said.text, detail: nil)
            case .work(let work):
                guard let first = work.numbers.first, let step = work.stepIDs.first, numbers?.contains(first) ?? true
                else { return nil }
                let failed = work.failedCount > 0 ? Localized.text("%lld failed", work.failedCount) : nil
                let detail = [work.tally, work.detourWords, failed].compactMap { $0 }.joined(separator: " \u{00B7} ")
                return Moment(
                    id: work.id, stepID: step, kind: .work, text: work.words, detail: detail.isEmpty ? nil : detail)
            case .thought, .ask, .answer: return nil
            }
        }
    }

    /// The stage whose steps hold this one.
    public func stage(containing number: Int) -> Stage? { stages.first { $0.row.numbers.contains(number) } }
}
