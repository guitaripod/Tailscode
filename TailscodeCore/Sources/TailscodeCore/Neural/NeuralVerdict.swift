import Foundation

/// What a step and a turn are in the reader's terms, derived once and worn by every surface: a
/// chip, a list mark, a node's ring, a card's clause. The vocabulary reports the outcome, not the
/// path: a turn that answered is Done however many of its steps hit an error, and an error the
/// agent got past, fixed on a retry or left behind as it went on, is part of the way and wears
/// the quiet ink. Red is the ending's alone: a step is `failed` only when the turn failed on it,
/// and the error's own output is evidence and keeps its ink.
public enum NeuralVerdict {
    /// How many tool messages the agent may take after an error, in a turn still running, and
    /// still be trying again; past that it has moved on.
    public static let movedOnAfter = 3

    public enum Step: Sendable, Equatable, CaseIterable {
        case done
        /// An error, and a later step of the same file or command passed.
        case fixed
        /// An error the turn went on past: more calls came after it, or the agent answered.
        case movedOn
        /// The error a failed turn ended on.
        case failed
        /// An error in a turn still running that the agent has not yet moved on from.
        case tryingAgain
        case running
        case waiting
        case stalled
        case stopped

        /// The chip's words in the reader's terms: "Fixed on retry", "Moved on", "Failed".
        public var word: String {
            switch self {
            case .done: return NeuralReading.verdictDone
            case .fixed: return NeuralReading.verdictFixed
            case .movedOn: return NeuralReading.verdictMovedOn
            case .failed: return NeuralReading.verdictFailed
            case .tryingAgain: return NeuralReading.verdictHitError
            case .running: return NeuralReading.verdictRunning
            case .waiting: return NeuralReading.verdictWaiting
            case .stalled: return NeuralReading.verdictStuck
            case .stopped: return NeuralReading.verdictStopped
            }
        }

        /// An error the agent got past is quiet, an error it is on right now is attention, the
        /// error a turn failed on is danger, running is live.
        public var tone: NeuralTone {
            switch self {
            case .done, .stopped, .fixed, .movedOn: return .quiet
            case .tryingAgain, .waiting, .stalled: return .attention
            case .failed: return .danger
            case .running: return .live
            }
        }

        /// The chip kind the readout wears for it.
        public var chipKind: NeuralReadout.ChipKind {
            switch self {
            case .done: return .done
            case .fixed: return .fixed
            case .movedOn: return .movedOn
            case .failed: return .failed
            case .tryingAgain: return .hitError
            case .running: return .running
            case .waiting: return .waiting
            case .stalled: return .stalled
            case .stopped: return .stopped
            }
        }

        /// Whether a list marks it: a step that is done says nothing.
        public var isMarked: Bool { self != .done }

        /// The step ended in an error, whatever became of it.
        public var isError: Bool {
            self == .fixed || self == .movedOn || self == .failed || self == .tryingAgain
        }

        /// An error the turn got past.
        public var isDetour: Bool { self == .fixed || self == .movedOn }
    }

    public enum Turn: Sendable, Equatable {
        case done
        /// Done, and `count` of its steps hit an error on the way, fixed or left behind.
        case doneAfterErrors(Int)
        case needsYou
        case working
        case stuck
        case stopped
        /// The turn ended without a word.
        case didntAnswer
        case failed

        /// "Done", "Done, 4 errors on the way", "Needs you", "Working", "Stuck", "Stopped",
        /// "Didn't answer", "Failed".
        public var word: String {
            switch self {
            case .done: return NeuralReading.verdictDone
            case .doneAfterErrors(let count): return NeuralReading.doneOnTheWay(count)
            case .needsYou: return NeuralReading.verdictNeedsYou
            case .working: return NeuralReading.verdictWorking
            case .stuck: return NeuralReading.verdictStuck
            case .stopped: return NeuralReading.verdictStopped
            case .didntAnswer: return NeuralReading.verdictDidntAnswer
            case .failed: return NeuralReading.verdictFailed
            }
        }

        /// The pill's words: a turn that hit errors on the way is the same "Done" as a clean one,
        /// and counts them in a quiet clause beside it.
        public var pillWord: String {
            if case .doneAfterErrors = self { return NeuralReading.verdictDone }
            return word
        }

        /// The pill's tone, which is the turn's.
        public var pillTone: NeuralTone { tone }

        /// The ending's tone: only a turn that failed is danger, and a done turn is quiet however
        /// it got there.
        public var tone: NeuralTone {
            switch self {
            case .done, .doneAfterErrors, .stopped, .didntAnswer: return .quiet
            case .needsYou, .stuck: return .attention
            case .working: return .live
            case .failed: return .danger
            }
        }

        /// A turn that finished its work and answered.
        public var isDone: Bool {
            switch self {
            case .done, .doneAfterErrors: return true
            case .needsYou, .working, .stuck, .stopped, .didntAnswer, .failed: return false
            }
        }
    }

    /// A step's verdict with the facts the words are written from.
    public struct StepReading: Sendable, Equatable {
        public let verdict: Step
        /// The later step that passed, for a fixed one.
        public let fixedBy: String?
        /// One-based, the passing step's.
        public let fixedByNumber: Int?
        /// What the error said, short: "switch must be exhaustive".
        public let error: String?

        public var word: String { verdict.word }
        public var tone: NeuralTone { verdict.tone }

        /// The sentence under a chip: "It failed here (switch must be exhaustive) and passed at
        /// step 12." for a fixed step, "It failed here (no such file) and the turn went on." for
        /// one the turn went past; nil for the others.
        public var detail: String? {
            switch verdict {
            case .fixed:
                guard let number = fixedByNumber else { return nil }
                return NeuralReading.fixedDetail(error: error, number: number)
            case .movedOn:
                return NeuralReading.movedOnDetail(error: error)
            case .done, .failed, .tryingAgain, .running, .waiting, .stalled, .stopped:
                return nil
            }
        }

        /// The chip and its sentence: "Fixed on retry. It failed here ... and passed at step 12."
        public var sentence: String {
            detail.map { Localized.text("%1$@. %2$@", word, $0) } ?? word
        }
    }

    /// A turn's verdict with every step's.
    public struct TurnReading: Sendable, Equatable {
        public let verdict: Turn
        public let steps: [StepReading]
        /// Errors a later step of the same file or command passed.
        public let fixed: Int
        /// Errors the turn went on past without putting right.
        public let movedOn: Int
        /// Errors the turn failed on.
        public let failed: Int
        public let firstFailedStepID: String?

        /// Errors the turn got past, fixed or left behind.
        public var detours: Int { fixed + movedOn }

        /// The words the card's headline clause wears: "4 errors on the way", "1 step failed";
        /// nil for a turn that is done cleanly, working or waiting, which say so elsewhere.
        public var clause: String? {
            switch verdict {
            case .doneAfterErrors(let count): return NeuralReading.errorsOnTheWay(count)
            case .failed:
                return failed > 0 ? NeuralReading.stepsFailed(failed) : NeuralReading.verdictFailed
            case .didntAnswer: return NeuralReading.verdictDidntAnswer
            case .done, .needsYou, .working, .stuck, .stopped: return nil
            }
        }

        /// Whether the clause counts the errors on the way rather than an ending.
        public var clauseIsDetours: Bool {
            if case .doneAfterErrors = verdict { return true }
            return false
        }

        public var word: String { verdict.word }
        public var tone: NeuralTone { verdict.tone }

        /// "4 errors on the way": the errors the turn got past, nil when none.
        public var onTheWay: String? { detours > 0 ? NeuralReading.errorsOnTheWay(detours) : nil }
    }

    /// Reads a turn once: O(steps).
    public static func read(_ turn: NeuralTurn) -> TurnReading {
        let steps = turn.steps
        let running = turn.outcome == .running
        let passes = passingIndices(steps)
        var readings: [StepReading] = []
        readings.reserveCapacity(steps.count)
        var fixed = 0
        var movedOn = 0
        var failed = 0
        var firstFailed: String?
        for (index, step) in steps.enumerated() {
            let reading = reading(of: step, at: index, steps: steps, running: running, passes: passes)
            readings.append(reading)
            switch reading.verdict {
            case .fixed: fixed += 1
            case .movedOn: movedOn += 1
            case .failed:
                failed += 1
                if firstFailed == nil { firstFailed = step.id }
            case .done, .tryingAgain, .running, .waiting, .stalled, .stopped: break
            }
        }
        let verdict = turnVerdict(turn, detours: fixed + movedOn, failed: failed, steps: steps)
        return TurnReading(
            verdict: verdict, steps: readings, fixed: fixed, movedOn: movedOn, failed: failed,
            firstFailedStepID: firstFailed)
    }

    /// The verdicts of steps their own turn already settled, for a surface that holds the steps
    /// alone: it reads each step's fate as the turn left it and never settles them again, which
    /// would forget the answer the turn ended on and read an error it got past as its ending.
    public static func readSettled(_ steps: [NeuralStep], running: Bool) -> [StepReading] {
        let passes = passingIndices(steps)
        return steps.indices.map { reading(of: steps[$0], at: $0, steps: steps, running: running, passes: passes) }
    }

    /// One step's verdict without reading the turn: for a surface that has a step and its turn.
    public static func step(at index: Int, in turn: NeuralTurn) -> StepReading {
        let steps = turn.steps
        guard steps.indices.contains(index) else {
            return StepReading(verdict: .done, fixedBy: nil, fixedByNumber: nil, error: nil)
        }
        return reading(
            of: steps[index], at: index, steps: steps, running: turn.outcome == .running,
            passes: passingIndices(steps))
    }

    /// Gives every error of a turn its fate from how the turn ended: fixed where a later step of
    /// the same file or command passed; moved on where the agent answered or took more calls
    /// after it (a running turn's after `movedOnAfter` of them); open while a running agent is
    /// still on it; cut off where the turn was stopped on it; and the turn's failure only where
    /// it was the last thing the turn did and no answer came after it. O(steps).
    public static func settle(_ steps: inout [NeuralStep], outcome: NeuralOutcome, answered: Bool) {
        guard steps.contains(where: { $0.status == .failed || $0.fate != nil }) else { return }
        let later = toolGroupsAfter(steps)
        for index in steps.indices {
            let step = steps[index]
            let fate: NeuralErrorFate? =
                step.status == .failed
                ? fate(recovered: step.recovered, groupsAfter: later[index], outcome: outcome, answered: answered)
                : nil
            if step.fate != fate { steps[index].fate = fate }
        }
    }

    private static func fate(
        recovered: Bool, groupsAfter: Int, outcome: NeuralOutcome, answered: Bool
    ) -> NeuralErrorFate {
        if recovered { return .fixed }
        switch outcome {
        case .running: return groupsAfter < movedOnAfter ? .open : .movedOn
        case .stopped, .interrupted: return groupsAfter == 0 ? .cutOff : .movedOn
        case .settled, .failed, .answerless: return groupsAfter == 0 && !answered ? .endedTurn : .movedOn
        }
    }

    /// A question or an approval that still stands is the first thing to say about a turn that runs or
    /// came to its own end: an agent that ends its turn on a question is not done until it has the
    /// answer. A turn that failed or was cut off waits on nobody.
    private static func turnVerdict(
        _ turn: NeuralTurn, detours: Int, failed: Int, steps: [NeuralStep]
    ) -> Turn {
        let isAsking = steps.contains { $0.status == .waitingApproval || $0.status == .waitingAnswer }
        switch turn.outcome {
        case .running, .settled, .answerless:
            if isAsking { return .needsYou }
        case .failed, .stopped, .interrupted: break
        }
        switch turn.outcome {
        case .running:
            if steps.contains(where: { $0.status == .stalled }) { return .stuck }
            return .working
        case .failed: return .failed
        case .stopped, .interrupted: return .stopped
        case .answerless: return failed > 0 ? .failed : .didntAnswer
        case .settled:
            if failed > 0 { return .failed }
            return detours > 0 ? .doneAfterErrors(detours) : .done
        }
    }

    private static func reading(
        of step: NeuralStep, at index: Int, steps: [NeuralStep], running: Bool,
        passes: [Identity: [Int]]
    ) -> StepReading {
        func plain(_ verdict: Step) -> StepReading {
            StepReading(verdict: verdict, fixedBy: nil, fixedByNumber: nil, error: nil)
        }
        switch step.status {
        case .ok: return plain(.done)
        case .running: return plain(.running)
        case .waitingApproval, .waitingAnswer: return plain(.waiting)
        case .stalled: return plain(.stalled)
        case .stopped: return plain(.stopped)
        case .failed:
            let error = errorSummary(of: step)
            func errored(_ verdict: Step) -> StepReading {
                StepReading(verdict: verdict, fixedBy: nil, fixedByNumber: nil, error: error)
            }
            switch step.fate {
            case .fixed:
                guard let passing = passer(of: step, at: index, passes: passes) else { return errored(.fixed) }
                return StepReading(
                    verdict: .fixed, fixedBy: steps[passing].id, fixedByNumber: passing + 1, error: error)
            case .movedOn: return errored(.movedOn)
            case .open: return errored(running ? .tryingAgain : .movedOn)
            case .cutOff: return errored(.stopped)
            case .endedTurn, nil: return errored(.failed)
            }
        }
    }

    /// The identity a retry shares with the step it retries: a command, or a tool and its file.
    struct Identity: Hashable {
        let tie: NeuralTie
        /// The tool that used the file; nil for a command.
        let tool: String?
    }

    static func identity(of step: NeuralStep) -> Identity? {
        step.tie.map { Identity(tie: $0, tool: step.tieIsCommand ? nil : step.title) }
    }

    /// The indices of the steps that passed where another had failed, by identity, in order.
    private static func passingIndices(_ steps: [NeuralStep]) -> [Identity: [Int]] {
        var out: [Identity: [Int]] = [:]
        for step in steps where step.status == .failed && step.fate == .fixed {
            if let key = identity(of: step) { out[key] = [] }
        }
        guard !out.isEmpty else { return out }
        for (index, step) in steps.enumerated() where step.status == .ok {
            if let key = identity(of: step) { out[key]?.append(index) }
        }
        return out
    }

    private static func passer(of step: NeuralStep, at index: Int, passes: [Identity: [Int]]) -> Int? {
        guard let key = identity(of: step), let list = passes[key] else { return nil }
        var low = 0
        var high = list.count
        while low < high {
            let mid = (low + high) / 2
            if list[mid] <= index { low = mid + 1 } else { high = mid }
        }
        return low < list.count ? list[low] : nil
    }

    /// For every step, how many other messages of tool calls came after it.
    private static func toolGroupsAfter(_ steps: [NeuralStep]) -> [Int] {
        var out = [Int](repeating: 0, count: steps.count)
        var seen = Set<Int>()
        for index in steps.indices.reversed() {
            let group = steps[index].group
            out[index] = seen.count - (seen.contains(group) ? 1 : 0)
            if NeuralReading.isTool(steps[index]) { seen.insert(group) }
        }
        return out
    }

    /// What an error said, short: the first line of its output that names the error, with
    /// anything before "error:" dropped.
    public static func errorSummary(of step: NeuralStep) -> String? {
        if let said = step.errorSaid { return said }
        let line = NeuralReadoutBuilder.errorLine(of: step)
        guard !line.isEmpty else { return nil }
        var text = line
        if let range = line.range(of: "error:", options: .caseInsensitive) {
            text = String(line[range.upperBound...])
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return NeuralReadoutText.capped(text, limit: 80).text
    }
}

extension NeuralReading {
    public static var verdictDone: String { Localized.text("Done") }
    public static var verdictFixed: String { Localized.text("Fixed on retry") }
    public static var verdictMovedOn: String { Localized.text("Moved on") }
    public static var verdictFailed: String { Localized.text("Failed") }
    public static var verdictHitError: String { Localized.text("Hit an error") }
    public static var verdictRunning: String { Localized.text("Running") }
    public static var verdictWaiting: String { Localized.text("Waiting for you") }
    public static var verdictStuck: String { Localized.text("Stuck") }
    public static var verdictStopped: String { Localized.text("Stopped") }
    public static var verdictNeedsYou: String { Localized.text("Needs you") }
    public static var verdictWorking: String { Localized.text("Working") }
    public static var verdictDidntAnswer: String { Localized.text("Didn't answer") }

    /// "Done, 1 error on the way", "Done, 4 errors on the way".
    public static func doneOnTheWay(_ count: Int) -> String {
        Localized.text("%1$@, %2$@", verdictDone, errorsOnTheWay(count))
    }

    /// "1 error on the way", "4 errors on the way": the errors a turn got past, fixed or left
    /// behind, in the quiet ink beside a Done.
    public static func errorsOnTheWay(_ count: Int) -> String {
        count == 1 ? Localized.text("1 error on the way") : Localized.text("%lld errors on the way", count)
    }

    /// "1 error", "4 errors": the same count where the words around it already say whose.
    public static func errorCount(_ count: Int) -> String {
        count == 1 ? Localized.text("1 error") : Localized.text("%lld errors", count)
    }

    /// The heading over the errors a done turn got past.
    public static var onTheWayLabel: String { Localized.text("On the way") }

    /// The heading over the steps a failed turn failed on.
    public static var whereItFailedLabel: String { Localized.text("Where it failed") }

    /// "1 step failed", "2 steps failed": the steps a failed turn ended on.
    public static func stepsFailed(_ count: Int) -> String {
        count == 1 ? Localized.text("1 step failed") : Localized.text("%lld steps failed", count)
    }

    /// "It failed here (switch must be exhaustive) and passed at step 12."
    public static func fixedDetail(error: String?, number: Int) -> String {
        guard let error, !error.isEmpty else {
            return Localized.text("It failed here and passed at step %lld.", number)
        }
        return Localized.text("It failed here (%1$@) and passed at step %2$lld.", error, number)
    }

    /// "It failed here (no such file) and the turn went on."
    public static func movedOnDetail(error: String?) -> String {
        guard let error, !error.isEmpty else { return Localized.text("It failed here and the turn went on.") }
        return Localized.text("It failed here (%@) and the turn went on.", error)
    }

    /// "fixed an error at step 8": a work line's quiet words.
    public static func fixedAtStep(_ number: Int) -> String {
        Localized.text("fixed an error at step %lld", number)
    }

    /// The status word of a step in the reader's terms: "fixed on retry" for a failure a later
    /// step passed, "moved on" for one the turn went past, the raw status word otherwise.
    public static func statusWord(of step: NeuralStep) -> String {
        guard step.status == .failed else { return statusWord(step.status) }
        switch step.fate {
        case .fixed: return Localized.text("fixed on retry")
        case .movedOn: return Localized.text("moved on")
        case .open, .cutOff: return Localized.text("hit an error")
        case .endedTurn, nil:
            return step.recovered ? Localized.text("fixed on retry") : statusWord(step.status)
        }
    }
}

/// Holds the reading the model last made, so every surface asks it for free.
final class NeuralVerdictCache: @unchecked Sendable {
    private let lock = NSLock()
    private var stamp: Int?
    private var held: NeuralVerdict.TurnReading?

    func reading(stamp wanted: Int, make: () -> NeuralVerdict.TurnReading) -> NeuralVerdict.TurnReading {
        lock.lock()
        defer { lock.unlock() }
        if let held, stamp == wanted { return held }
        let built = make()
        held = built
        stamp = wanted
        return built
    }
}

extension NeuralBrainModel {
    /// Every step's verdict and the turn's, read once per change.
    public var verdicts: NeuralVerdict.TurnReading {
        let turn = self.turn
        return verdictCache.reading(stamp: accountStamp) { NeuralVerdict.read(turn) }
    }

    /// The turn's verdict.
    public var turnVerdict: NeuralVerdict.Turn { verdicts.verdict }

    /// A step's verdict, from the one reading.
    public func verdict(ofStep id: String) -> NeuralVerdict.StepReading? {
        guard let index = indexByID[id], verdicts.steps.indices.contains(index) else { return nil }
        return verdicts.steps[index]
    }
}
