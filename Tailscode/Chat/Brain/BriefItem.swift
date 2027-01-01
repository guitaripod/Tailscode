import TailscodeCore
import UIKit

/// A part of the page a figure at its head goes to.
enum BriefSection: String {
    case story
    case errors
    case changed
    case checks

    var headingID: String { "heading:\(rawValue)" }

    var title: String {
        switch self {
        case .story: return Localized.text("Story")
        case .errors: return Localized.text("Errors")
        case .changed: return Localized.text("Files changed")
        case .checks: return Localized.text("Checks")
        }
    }
}

/// A row of a turn's page and everything it draws, so two that are equal look the same.
enum BriefItem: Equatable {
    case hero(title: String, sentence: String, isModelWritten: Bool)
    case ask(NeuralAccount.Ask, NeuralStep?)
    case live(NeuralAccount.LiveStep, age: String, isSilent: Bool)
    case facts([NeuralBrief.Fact])
    case answer(String)
    case plan(NeuralAccount.Plan, isOpen: Bool)
    case heading(BriefSection, String?)
    case stage(NeuralBrief.Stage, isOpen: Bool, isFirst: Bool, isLast: Bool)
    case moment(NeuralBrief.Moment, isInStage: Bool, hasRail: Bool)
    case trouble(NeuralBrief.Trouble)
    case change(NeuralAccount.Change)
    case check(NeuralAccount.Check)
    case more(BriefSection, String)

    enum Kind: String, CaseIterable {
        case hero, ask, live, facts, answer, plan, heading, stage, moment, trouble, change, check, more

        @MainActor var cell: BriefCell.Type {
            switch self {
            case .hero: return BriefHeroCell.self
            case .ask: return BriefAskCell.self
            case .live: return BriefLiveCell.self
            case .facts: return BriefFactsCell.self
            case .answer: return BriefAnswerCell.self
            case .plan: return BriefPlanCell.self
            case .heading: return BriefHeadingCell.self
            case .stage: return BriefStageCell.self
            case .moment: return BriefMomentCell.self
            case .trouble, .change, .check: return BriefRowCell.self
            case .more: return BriefMoreCell.self
            }
        }
    }

    var kind: Kind {
        switch self {
        case .hero: return .hero
        case .ask: return .ask
        case .live: return .live
        case .facts: return .facts
        case .answer: return .answer
        case .plan: return .plan
        case .heading: return .heading
        case .stage: return .stage
        case .moment: return .moment
        case .trouble: return .trouble
        case .change: return .change
        case .check: return .check
        case .more: return .more
        }
    }

    var isPressable: Bool {
        switch self {
        case .hero, .ask, .facts, .heading: return false
        default: return true
        }
    }

    /// The words a long press offers to quote or copy.
    var quotable: String? {
        switch self {
        case .hero(let title, let sentence, _): return [title, sentence].filter { !$0.isEmpty }.joined(separator: "\n")
        case .answer(let words): return words
        case .moment(let moment, _, _): return moment.text
        case .trouble(let trouble): return trouble.line.isEmpty ? trouble.title : "\(trouble.title)\n\(trouble.line)"
        case .change(let change): return change.path
        case .check(let check): return check.command
        default: return nil
        }
    }

    /// The page's rows in the order a person asks: what it is, whether it needs them, what it is
    /// on, what it came to, and then how it got there. An error still in the way stands before the
    /// story; one the agent got past stands after it.
    @MainActor
    static func make(
        content: BriefView.Content, isOpen: (NeuralBrief.Stage) -> Bool, showsAll: Set<BriefSection>, showsPlan: Bool
    ) -> [(id: String, item: BriefItem)] {
        let account = content.account
        let brief = content.brief
        var rows: [(id: String, item: BriefItem)] = []
        if let hero = hero(account: account, pane: content.pane) { rows.append(("hero", hero)) }
        if let ask = account.askItem { rows.append(("ask", .ask(ask, content.ask))) }
        if account.askItem == nil, let live = account.live {
            rows.append(
                ("live", .live(
                    live, age: content.vitals.silentWords ?? content.vitals.lastOutputWords ?? "",
                    isSilent: content.vitals.isSilent)))
        }
        if let answer = account.result?.answer { rows.append(("answer", .answer(answer))) }
        if !brief.facts.isEmpty { rows.append(("facts", .facts(brief.facts))) }
        if let plan = account.plan { rows.append(("plan", .plan(plan, isOpen: showsPlan))) }
        let blocked = brief.troubles.contains(where: \.isOpen)
        if blocked { rows += troubles(brief, showsAll: showsAll) }
        rows += story(account: account, brief: brief, isOpen: isOpen)
        if !blocked { rows += troubles(brief, showsAll: showsAll) }
        rows += section(.changed, of: brief.changes, showsAll: showsAll, trailing: NeuralReading.tally(
            brief.changes.reduce(0) { $0 + $1.added }, brief.changes.reduce(0) { $0 + $1.removed }),
            more: { Localized.text("%lld more files", $0) }) { ("change:\($0.path)", .change($0)) }
        rows += section(.checks, of: brief.checks, showsAll: showsAll, trailing: nil, more: { Localized.text("Show all %lld", $0 + BriefView.fewest) }) {
            ("check:\($0.stepID)", .check($0))
        }
        return rows
    }

    private static func hero(account: NeuralAccount, pane: NeuralGistPane?) -> BriefItem? {
        if let pane, !pane.title.isEmpty {
            let repeats = account.result?.answer?.hasPrefix(pane.now) ?? false
            return .hero(title: pane.title, sentence: repeats ? "" : pane.now, isModelWritten: pane.isModelWritten && !pane.isWriting)
        }
        guard let asked = account.asked?.lines.first(where: { !$0.isEmpty }) else { return nil }
        return .hero(title: asked, sentence: "", isModelWritten: false)
    }

    private static func troubles(_ brief: NeuralBrief, showsAll: Set<BriefSection>) -> [(id: String, item: BriefItem)] {
        section(.errors, of: brief.troubles, showsAll: showsAll, trailing: nil, more: { Localized.text("%lld more errors", $0) }) {
            ("trouble:\($0.id)", .trouble($0))
        }
    }

    /// The stages with what was said and done in the open ones, or, for a turn too short to have
    /// any, what was said and done alone.
    private static func story(
        account: NeuralAccount, brief: NeuralBrief, isOpen: (NeuralBrief.Stage) -> Bool
    ) -> [(id: String, item: BriefItem)] {
        guard !brief.stages.isEmpty else {
            let moments = NeuralBrief.moments(of: account, in: nil)
            guard !moments.isEmpty else { return [] }
            return [(BriefSection.story.headingID, .heading(.story, nil))]
                + moments.map { ($0.id, .moment($0, isInStage: false, hasRail: false)) }
        }
        var rows: [(id: String, item: BriefItem)] = [(BriefSection.story.headingID, .heading(.story, nil))]
        for (place, stage) in brief.stages.enumerated() {
            let open = isOpen(stage)
            let last = place == brief.stages.count - 1
            rows.append((stage.id, .stage(stage, isOpen: open, isFirst: place == 0, isLast: last)))
            guard open else { continue }
            rows += NeuralBrief.moments(of: account, in: stage).map {
                ($0.id, .moment($0, isInStage: true, hasRail: !last))
            }
        }
        return rows
    }

    private static func section<Value>(
        _ section: BriefSection, of values: [Value], showsAll: Set<BriefSection>, trailing: String?,
        more: (Int) -> String, row: (Value) -> (id: String, item: BriefItem)
    ) -> [(id: String, item: BriefItem)] {
        guard !values.isEmpty else { return [] }
        let whole = showsAll.contains(section) || values.count <= BriefView.fewest + 1
        let shown = whole ? values[...] : values.prefix(BriefView.fewest)
        var rows = [(section.headingID, BriefItem.heading(section, trailing))] + shown.map(row)
        if !whole { rows.append(("more:\(section.rawValue)", .more(section, more(values.count - shown.count)))) }
        return rows
    }
}
