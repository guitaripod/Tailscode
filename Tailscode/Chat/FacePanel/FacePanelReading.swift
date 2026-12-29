import CodingAgentKit
import TailscodeCore
import UIKit

/// What the face's panel says about its chat, read afresh whenever the chat moves. Only what is drawn is here: the
/// menus behind it are built as they open.
struct FacePanelReading: Equatable {
    /// A verb of the turn, with the weight it is drawn at.
    enum Turn: Hashable {
        case stop
        case stopWork
        case nudge(String)
        case regenerate
    }

    /// One of the four places a chat's quieter verbs are filed under.
    enum Place: CaseIterable {
        case project, agent, goTo, chat
    }

    /// The turn's verbs a row at a time, the first of a row the one that leads it.
    var turn: [[Turn]] = []
    var mind = Mind()
    var hasAnswer = false
    /// The one live fact under each place's name.
    var facts: [Place: String] = [:]

    /// Who answers, what its last turn was made of and what the chat has used.
    struct Mind: Equatable {
        var agent = ""
        var model = ModelDialPill.Content(modelWord: "", chip: nil, effort: nil, options: [], choosesModel: false)
        var details: [String] = []
        /// Whether slots of the party can be taken here, or the catalog is all there is to open.
        var hasParty = false

        /// The model where there is one to name, or whoever answers.
        var title: String { model.modelWord.isEmpty ? agent : model.modelWord }
        var subtitle: String {
            ((model.modelWord.isEmpty ? [] : [agent]) + details).filter { !$0.isEmpty }.joined(separator: " · ")
        }
        /// The last turn that did any work, and whose colours its steps wear.
        var pulse: TurnPulse?
        var face: NeuralFace?
        var gauges: [Gauge] = []
    }

    /// One of the panel's instruments. A figure may be in parts, each in the colour of what it counts.
    struct Gauge: Equatable {
        enum Kind: Hashable { case context, changes, plan, spend }
        enum Tone: Equatable { case context, plan, added, removed, changed, close, full }
        struct Part: Equatable {
            var text: String
            var tone: Tone?
        }
        struct Arc: Equatable {
            var share: Double
            var tone: Tone
        }

        let kind: Kind
        let name: String
        let figure: [Part]
        var arcs: [Arc] = []
        var spoken: String

        init(_ kind: Kind, name: String, figure: [Part], arcs: [Arc] = [], spoken: String? = nil) {
            self.kind = kind
            self.name = name
            self.figure = figure
            self.arcs = arcs
            self.spoken = spoken ?? figure.map(\.text).joined(separator: " ")
        }

        static func context(_ fill: ContextFill) -> Gauge {
            let tone: Tone = switch fill.tone {
            case .quiet: .context
            case .attention: .close
            case .danger: .full
            }
            return Gauge(
                .context, name: String(localized: "Context"),
                figure: [Part(text: fill.percent.map { "\($0)%" } ?? fill.badge, tone: tone == .context ? nil : tone)],
                arcs: fill.fraction.map { [Arc(share: $0, tone: tone)] } ?? [], spoken: fill.badge)
        }

        /// What stands uncommitted where the chat works: the lines written and taken out, or how many files where no
        /// line was counted, on the branch they are on.
        static func changes(_ git: GitState) -> Gauge? {
            guard git.isRepository else { return nil }
            let lines = git.insertions + git.deletions
            guard lines == 0 else {
                let written = Double(git.insertions) / Double(lines)
                return Gauge(
                    .changes, name: git.title,
                    figure: [Part(text: "+\(short(git.insertions))", tone: .added), Part(text: "−\(short(git.deletions))", tone: .removed)],
                    arcs: [Arc(share: written, tone: .added), Arc(share: 1 - written, tone: .removed)], spoken: git.spokenBadge)
            }
            let touched = git.stagedCount + git.changedCount + git.untrackedCount + git.conflictCount
            return Gauge(
                .changes, name: git.title,
                figure: [Part(text: touched == 0 ? String(localized: "Clean") : "~\(touched)", tone: touched == 0 ? nil : .changed)],
                arcs: touched == 0 ? [] : [Arc(share: 1, tone: .changed)], spoken: git.spokenBadge)
        }

        static func plan(_ window: UsageQuota.Gauge) -> Gauge {
            let share = min(1, max(0, window.fraction))
            let tone: Tone = QuotaSurface.isExhausted(share) ? .full : share >= 0.85 ? .close : .plan
            let isPlain = QuotaUnitSetting.current.kind == .percent
            let amount = isPlain ? QuotaSurface.windowAmount(window) : QuotaSurface.windowBrief(window)
            return Gauge(
                .plan, name: window.label, figure: [Part(text: amount, tone: tone == .plan ? nil : tone)],
                arcs: [Arc(share: share, tone: tone)])
        }

        private static func short(_ count: Int) -> String {
            count < 1_000 ? "\(count)" : count.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
        }
    }

    /// The rows of the turn: a stop alone on its line while something runs, and once the chat is quiet the nudges
    /// with another go beside them.
    static func turn(isBusy: Bool, canStop: Bool, hasWork: Bool, nudges: [String], canRegenerate: Bool) -> [[Turn]] {
        var rows: [[Turn]] = []
        if isBusy {
            if canStop { rows.append([.stop]) }
            if hasWork { rows.append([.stopWork]) }
            return rows
        }
        if hasWork { rows.append([.stopWork]) }
        let quiet = nudges.map(Turn.nudge) + (canRegenerate ? [.regenerate] : [])
        if !quiet.isEmpty { rows.append(quiet) }
        return rows
    }
}
