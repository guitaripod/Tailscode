import CodingAgentKit
import Foundation

/// One rung of a ladder drawn as a rail: a mark on the line, the rung's name with one short figure
/// or word at the far edge, and what is worth knowing about it underneath.
///
/// The board, a run and the composer all draw the same rail and differ only in what they put on it,
/// so a person who has read one ladder has read all three. A client draws marks and lines and
/// decides none of the words.
public struct DelegateRailRung: Sendable, Hashable, Identifiable {
    /// What the rung's own mark shows: its code while nothing has happened there, else what did.
    public enum Mark: Sendable, Hashable {
        case code
        case working
        case passed
        case failed
        case held
        case skipped
    }

    public struct Line: Sendable, Hashable {
        public var text: String
        public var tone: ActivityTone
        /// A model's name or a figure, set in the monospaced face.
        public var isCode: Bool

        public init(_ text: String, tone: ActivityTone = .quiet, isCode: Bool = false) {
            self.text = text
            self.tone = tone
            self.isCode = isCode
        }
    }

    public var tier: String
    public var title: String
    public var fullModel: String?
    public var mark: Mark
    /// The colour the mark wears.
    public var tone: ActivityTone
    /// Inside the range a run may spend. A rung outside it is drawn faint, whatever it says.
    public var isInRange: Bool
    /// The climb went from this rung to the next one, so the line between them is lit.
    public var isClimbed: Bool
    /// The figure or word at the far edge.
    public var trailing: Line?
    public var lines: [Line]

    public var id: String { tier }

    public var spoken: String {
        ([title, trailing?.text] + [fullModel] + lines.dropFirst(fullModel == nil ? 0 : 1).map(\.text))
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    init(
        tier: String, title: String, fullModel: String?, mark: Mark = .code, tone: ActivityTone = .quiet,
        isInRange: Bool = true, isClimbed: Bool = false, trailing: Line? = nil, lines: [Line] = []
    ) {
        self.tier = tier
        self.title = title
        self.fullModel = fullModel
        self.mark = mark
        self.tone = tone
        self.isInRange = isInRange
        self.isClimbed = isClimbed
        self.trailing = trailing
        self.lines = lines
    }

    static func leading(_ text: String) -> String {
        text.first.map { $0.uppercased() + text.dropFirst() } ?? text
    }
}

extension DelegateBoardRung {
    /// The rung as the board shows it: who answers there and what it has done across every class.
    public var rail: DelegateRailRung {
        var lines = [DelegateRailRung.Line(tone == .danger ? model : [model, health].compactMap { $0 }.joined(separator: " · "), isCode: true)]
        if tone == .danger, let health { lines.append(DelegateRailRung.Line(health, tone: .danger)) }
        lines.append(DelegateRailRung.Line(recordLine))
        return DelegateRailRung(
            tier: tier, title: DelegateRailRung.leading(title), fullModel: fullModel, tone: tone,
            trailing: rate.map { DelegateRailRung.Line($0, isCode: true) }, lines: lines)
    }
}

extension DelegateBoard {
    public var rail: [DelegateRailRung] { ladderRungs.map(\.rail) }

    /// The ladder a packet is about to climb: the range it resolves to lit, the first and last rung
    /// of it named, and each rung's record for the class being written.
    public func rail(draft: DelegateDraft) -> [DelegateRailRung] {
        let plan = draft.plan(capabilities: capabilities, tierOrder: tierOrder, names: tierNames)
        let order = tierOrder
        let start = plan.start.flatMap(order.firstIndex(of:)) ?? 0
        let ceiling = plan.ceiling.flatMap(order.firstIndex(of:)) ?? max(order.count - 1, 0)
        return composerRungs(taskClass: draft.taskClass).enumerated().map { index, rung in
            var lines: [DelegateRailRung.Line] = []
            if let model = rung.model { lines.append(DelegateRailRung.Line(DelegateWords.shortModel(model), isCode: true)) }
            let role: String?
            switch index {
            case start where start == ceiling: role = DelegateComposerWords.runsOnlyHere
            case start: role = DelegateComposerWords.startsHere
            case ceiling: role = DelegateComposerWords.stopsHere
            default: role = nil
            }
            let chosen = index == start && plan.startIsYours || index == ceiling && plan.ceilingIsYours
            if let role { lines.append(DelegateRailRung.Line(role, tone: chosen ? .live : .quiet)) }
            let inside = index >= start && index <= ceiling
            return DelegateRailRung(
                tier: rung.tier, title: DelegateRailRung.leading(tierNames[rung.tier] ?? rung.tier), fullModel: rung.model,
                tone: inside ? .live : .quiet, isInRange: inside, isClimbed: inside && index < ceiling,
                trailing: rung.note.map { DelegateRailRung.Line($0, isCode: true) }, lines: lines)
        }
    }
}

extension DelegateRunStory {
    /// The ladder as this run climbed it: what happened on every rung, how many tries it took there
    /// and how long they ran.
    public var rail: [DelegateRailRung] {
        let ladder = ladder
        return ladder.rungs.enumerated().map { index, rung in
            let tries = attempts.filter { $0.tier == rung.tier }
            let spent = tries.reduce(0) { $0 + $1.durationMS }
            var lines: [DelegateRailRung.Line] = []
            if let model = rung.model { lines.append(DelegateRailRung.Line(DelegateWords.shortModel(model), isCode: true)) }
            if !tries.isEmpty {
                lines.append(DelegateRailRung.Line("\(DelegateWords.attempts(tries.count)) · \(Elapsed.precise(milliseconds: spent))"))
            }
            let next = ladder.rungs.indices.contains(index + 1) ? ladder.rungs[index + 1].state : nil
            let climbed = rung.state == .failed || rung.state == .skipped
            let reached = next.map { ![.pending, .beyondCeiling, .belowStart].contains($0) } ?? false
            return DelegateRailRung(
                tier: rung.tier, title: leadingName(rung.tier), fullModel: rung.model, mark: rung.state.mark,
                tone: rung.state.tone, isInRange: rung.state != .belowStart && rung.state != .beyondCeiling,
                isClimbed: climbed && reached,
                trailing: DelegateRailRung.Line(ladder.word(for: rung), tone: rung.state.tone), lines: lines)
        }
    }
}

extension DelegateRungState {
    public var mark: DelegateRailRung.Mark {
        switch self {
        case .current: return .working
        case .passed: return .passed
        case .failed: return .failed
        case .held: return .held
        case .skipped: return .skipped
        case .pending, .belowStart, .beyondCeiling: return .code
        }
    }
}

/// What pressing a rung of the composer's ladder offers. Every choice is in the menu by name, so
/// nothing about the ladder has to be discovered by dragging.
public struct DelegateRungChoice: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case start
        case ceiling
        case only
        case classDecides
    }

    public var kind: Kind
    public var title: String
    public var isChosen: Bool

    public var id: Kind { kind }

    public static func choices(tier: String, draft: DelegateDraft, tierOrder: [String]) -> [DelegateRungChoice] {
        let only = draft.tier == tier && draft.ceiling == tier
        var choices = [
            DelegateRungChoice(kind: .start, title: DelegateComposerWords.startHere, isChosen: draft.tier == tier && !only),
            DelegateRungChoice(kind: .ceiling, title: DelegateComposerWords.climbNoFurther, isChosen: draft.ceiling == tier && !only),
        ]
        if tierOrder.count > 1 {
            choices.append(DelegateRungChoice(kind: .only, title: DelegateComposerWords.onlyThisRung, isChosen: only))
        }
        if draft.tier != nil || draft.ceiling != nil {
            choices.append(DelegateRungChoice(kind: .classDecides, title: DelegateComposerWords.letClassDecide, isChosen: false))
        }
        return choices
    }
}

extension DelegateDraft {
    /// Takes one choice from a rung's menu. Taking the choice that already stands gives that end of
    /// the range back to the class, and an end the choice would cross moves with it, so the range on
    /// screen is always one the machine would run.
    public mutating func take(
        _ choice: DelegateRungChoice.Kind, at rung: String, capabilities: DelegateCapabilities?, tierOrder: [String]
    ) {
        func index(_ name: String?) -> Int? { name.flatMap { tierOrder.firstIndex(of: $0) } }
        guard let picked = index(rung) else { return }
        let only = tier == rung && ceiling == rung
        switch choice {
        case .start:
            guard tier != rung || only else { tier = nil; break }
            tier = rung
            if only { ceiling = nil }
            if let top = index(ceiling), top < picked { ceiling = nil }
        case .ceiling:
            guard ceiling != rung || only else { ceiling = nil; break }
            ceiling = rung
            if only { tier = nil }
            if let bottom = index(plan(capabilities: capabilities, tierOrder: tierOrder).start), bottom > picked { tier = rung }
        case .only:
            tier = only ? nil : rung
            ceiling = only ? nil : rung
        case .classDecides:
            tier = nil
            ceiling = nil
        }
    }
}
