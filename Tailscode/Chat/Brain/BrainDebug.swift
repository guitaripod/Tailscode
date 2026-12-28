import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore
import UIKit

/// What a debug launch can force on a brain so every state can be photographed without a turn to
/// wait for and without a tap, which `simctl` cannot send: `TAILSCODE_NEURAL_STATE` names an
/// `ActivityKind` (`thinking`, `usingTool`, `delegating`, `needsApproval`, `needsAnswer`, `failed`,
/// `stalled`, `compacting`, `inBackground`, `offline`), `TAILSCODE_NEURAL_OPEN` is `1`, `0` or
/// `first`, and `TAILSCODE_NEURAL_WALK` drives a brain on a clock (see `BrainWalk`). A release
/// build reads none of it.
enum BrainDebug {
    #if DEBUG
        private static let environment = ProcessInfo.processInfo.environment
    #endif

    #if DEBUG
        @MainActor private static var rebase: TimeInterval?
        @MainActor private static var noted = 0
    #endif

    /// With `TAILSCODE_BENCH_OPEN` set, says what a pass of the store or the making of a model
    /// cost the main thread, so the open bench can tell Ironwit's share of an open from the rest.
    @MainActor static func note(
        _ what: String, since began: CFTimeInterval, detail: @autoclosure () -> String = ""
    ) {
        #if DEBUG
            guard environment["TAILSCODE_BENCH_OPEN"] != nil, noted < 600 else { return }
            noted += 1
            let spent = (CACurrentMediaTime() - began) * 1000
            MidgarLog.info(
                "bench brain \(what) ms=\(String(format: "%.2f", spent)) \(detail())", category: .performance)
        #endif
    }

    /// The time the brain reads ages against. A debug launch that forces a live state shifts it so
    /// the demo's running turn began about a minute ago rather than days ago, and it keeps ticking;
    /// everywhere else it is the clock's own.
    @MainActor static var now: Date {
        #if DEBUG
            return Date().addingTimeInterval(rebase ?? 0)
        #else
            return Date()
        #endif
    }

    /// Reads the demo's running turn for the shift above; a debug launch only.
    @MainActor static func adopt(_ turn: NeuralTurn) {
        #if DEBUG
            guard forcedActivity != nil, rebase == nil, turn.outcome == .running,
                let began = turn.steps.first?.at
            else { return }
            rebase = began.addingTimeInterval(74).timeIntervalSinceNow
        #endif
    }

    /// `TAILSCODE_NEURAL_WIDTH=<points>` lays every brain row out that wide and scales it into the
    /// cell, which is how the two-column account is looked at on a screen too narrow to reach it.
    static var forcedWidth: CGFloat? {
        #if DEBUG
            return environment["TAILSCODE_NEURAL_WIDTH"].flatMap(Double.init).map { CGFloat($0) }
        #else
            return nil
        #endif
    }

    /// `TAILSCODE_NEURAL_SLOWMO=<n>` stretches the move n times so a still screenshot can read it
    /// frame by frame; 1 everywhere else.
    static var slowMotion: Double {
        #if DEBUG
            return environment["TAILSCODE_NEURAL_SLOWMO"].flatMap(Double.init).map { max($0, 1) } ?? 1
        #else
            return 1
        #endif
    }

    static var forcedActivity: ActivityKind? {
        #if DEBUG
            guard let name = environment["TAILSCODE_NEURAL_STATE"] else { return nil }
            switch name {
            case "thinking": return .thinking
            case "working": return .working
            case "writing": return .writing
            case "usingTool", "reading": return .usingTool(name: "Read", kind: .fileRead)
            case "editing": return .usingTool(name: "Edit", kind: .fileEdit)
            case "shell": return .usingTool(name: "Bash", kind: .shell)
            case "delegating": return .delegating(active: 1)
            case "needsApproval": return .needsApproval
            case "needsAnswer": return .needsAnswer
            case "failed": return .failed
            case "stalled": return .stalled(tasks: 1)
            case "compacting": return .compacting
            case "retrying": return .retrying(attempt: 1)
            case "inBackground": return .inBackground(tasks: 2)
            case "offline": return .offline
            case "queued": return .queued(1)
            default: return nil
            }
        #else
            return nil
        #endif
    }

    /// Writes what saying turns in short has cost the main thread to the performance log every
    /// two seconds it changed: `IN_SHORT calls=… ms=… worstUs=… outlines=… requests=…`.
    @MainActor private static func watchGistCost() {
        #if DEBUG
            Task {
                var last = NeuralGistDesk.Cost()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    let now = NeuralGistDesk.shared.cost
                    guard now != last else { continue }
                    let line =
                        "IN_SHORT calls=\(now.calls - last.calls) ms=\(String(format: "%.2f", Double(now.nanoseconds - last.nanoseconds) / 1e6)) worstUs=\(now.worst / 1000) outlines=\(now.outlines) requests=\(NeuralGistDesk.shared.requests)"
                    last = now
                    MidgarLog.info(line, category: .performance)
                }
            }
        #endif
    }

    /// `TAILSCODE_GIST=off` tells no turn in short for this launch, `outline` tells it from the
    /// turn's own words with no model whatever the phone has filed, `device` has the phone's own
    /// model tell it whatever is filed, and
    /// `TAILSCODE_GIST=<address>|<model>|<name>` has that model tell them, whatever the phone has
    /// filed and without writing to it: how a telling is priced on a device that is somebody's.
    @MainActor static func stageGist() {
        #if DEBUG
            guard let value = environment["TAILSCODE_GIST"], !value.isEmpty else { return }
            watchGistCost()
            if value == "off" {
                NeuralGistDesk.shared.isMuted = true
                return
            }
            if value == "device" {
                NeuralGistDesk.shared.pinDevice()
                return
            }
            if value == "outline" {
                NeuralGistDesk.shared.pinWriter(ImageGenHelper(address: "https://nobody.invalid", model: "none"))
                return
            }
            let parts = value.split(separator: "|").map(String.init)
            guard parts.count >= 2 else { return }
            NeuralGistDesk.shared.pinWriter(
                ImageGenHelper(address: parts[0], model: parts[1], label: parts.count > 2 ? parts[2] : nil))
        #endif
    }

    /// `TAILSCODE_NEURAL_START=everything` (or `said`) starts every Ironwit's list there for this
    /// launch, whatever the phone remembers: a bench of the account wants the whole of it.
    @MainActor static func stageListStart() {
        #if DEBUG
            switch environment["TAILSCODE_NEURAL_START"] {
            case "everything": NeuralListStart.override = .everything
            case "said": NeuralListStart.override = .said
            default: break
            }
        #endif
    }

    /// Whether the launch asked for an open brain of its own, which every pass then re-reads.
    static var overridesOpen: Bool {
        #if DEBUG
            return environment["TAILSCODE_NEURAL_OPEN"] != nil
        #else
            return false
        #endif
    }

    /// The open brain the launch asked for, as a turn id: `""` closes every brain, `first` opens
    /// the oldest one. Nil leaves the policy's answer.
    static func openOverride(policy: NeuralOpenPolicy, turns: NeuralTurnList) -> String? {
        #if DEBUG
            switch environment["TAILSCODE_NEURAL_OPEN"] {
            case "0": return ""
            case "first": return turns.indices.lazy.map { turns.outline(at: $0) }.first { $0.isBrain }?.id
            case "1": return policy.latest
            default: return nil
            }
        #else
            return nil
        #endif
    }

    /// `TAILSCODE_NEURAL_WALK`: steps on a clock, `seconds:verb=value` separated by `;`, in place of
    /// the touches `simctl` cannot make. Verbs: `open` and `close` (the brain of the open or the
    /// latest turn), `openturn` (the nth brain, from one), `click` and `hover` (a step number),
    /// `key` (characters sent through the browse reducer, `esc`, `enter`, `up`, `down` and `space`
    /// by name), `chip` (a zone's filter by its key digit), `dive` (a zone name: think, sense,
    /// act, shell, delegate, say), `replay` (a fraction to hold the playhead at), `prov` (the nth
    /// chip), `rows`, `share`, `scroll` (points to scroll the account), `reader` (points to scroll the open reader of a
    /// whole file to, `y` or `y,x`), `unfold` (the nth work line), `row` (a step's
    /// row in the account, by its number), `folds` (every line opened or folded), `told` (the steps where the turn
    /// in short stands, `0` for the telling back) and `stage` (the sheet of the nth stage).
    static var walk: [(delay: Double, verb: String, value: String)] {
        #if DEBUG
            guard let script = environment["TAILSCODE_NEURAL_WALK"] else { return [] }
            return script.split(separator: ";").compactMap { step in
                let halves = step.split(separator: ":", maxSplits: 1)
                guard halves.count == 2, let delay = Double(halves[0]) else { return nil }
                let parts = halves[1].split(separator: "=", maxSplits: 1)
                return (delay, String(parts[0]), parts.count > 1 ? String(parts[1]) : "")
            }
        #else
            return []
        #endif
    }

    #if DEBUG
        @MainActor
        static func dumpTree(_ view: UIView, depth: Int, max: Int) {
            let pad = String(repeating: " ", count: max - depth)
            var extra = ""
            if let label = view as? UILabel { extra = " text=\(label.attributedText?.string ?? "")" }
            MidgarLog.info(
                "dump \(pad)\(type(of: view)) f=\(NSCoder.string(for: view.frame)) a=\(view.alpha) h=\(view.isHidden)\(extra)",
                category: .ui
            )
            guard depth > 0 else { return }
            for child in view.subviews { dumpTree(child, depth: depth - 1, max: max) }
        }
    #endif

    /// One line of the log per move: how many frames it drew and the longest gap between two of
    /// them, which is what a dropped frame is.
    static func logMove(turn: String, direction: String, frames: Int, maxGap: Double, duration: Double) {
        MidgarLog.info(
            "brain move turn=\(turn) direction=\(direction) frames=\(frames) maxGapMs=\(String(format: "%.1f", maxGap * 1000)) durationMs=\(String(format: "%.0f", duration * 1000))",
            category: .performance
        )
    }

    /// The conversation with its last turn put into the forced state: the answer taken away, and
    /// the last tool call left running, failed or waiting as the state needs. Everything the row
    /// builder and the brains read is read from this, so the transcript and the head agree.
    static func staged(
        _ messages: [ChatMessage]
    ) -> (messages: [ChatMessage], running: Bool, awaiting: NeuralAwaiting) {
        #if DEBUG
            guard let activity = forcedActivity else { return (messages, false, .none) }
            var staged = messages
            while let last = staged.last, last.role == .assistant, isAnswerOnly(last) {
                staged.removeLast()
            }
            guard let index = staged.lastIndex(where: { $0.role == .assistant }) else {
                return (staged, false, .none)
            }
            var message = staged[index]
            var awaiting = NeuralAwaiting()
            if let partIndex = message.parts.lastIndex(where: { part in
                if case .tool = part.kind { return true }
                return false
            }), case .tool(var call) = message.parts[partIndex].kind {
                switch activity {
                case .failed:
                    call.status = .error
                case .needsApproval, .usingTool, .delegating, .stalled, .needsAnswer:
                    call.status = .running
                    let id = "\(message.id):\(message.parts[partIndex].id)"
                    if case .needsApproval = activity { awaiting.approvals.insert(id) }
                    if case .needsAnswer = activity { awaiting.answers.insert(id) }
                    if case .stalled = activity { awaiting.stalled.insert(id) }
                default:
                    break
                }
                message.parts[partIndex].kind = .tool(call)
                staged[index] = message
            }
            let running: Bool
            switch activity {
            case .failed, .offline, .queued: running = false
            default: running = true
            }
            return (staged, running, awaiting)
        #else
            return (messages, false, .none)
        #endif
    }

    #if DEBUG
        private static func isAnswerOnly(_ message: ChatMessage) -> Bool {
            let kinds = message.parts.map(\.kind)
            return !kinds.isEmpty
                && kinds.allSatisfy {
                    if case .text = $0 { return true }
                    return false
                }
        }
    #endif
}

#if DEBUG
    /// What a walk step does to the brains on screen.
    @MainActor
    enum BrainWalk {
        static func run(
            verb: String, value: String, store: BrainStore, collection: UICollectionView,
            toggle: (String) -> Void, rows: (String) -> Void, share: (String) -> Void,
            refresh: () -> Void
        ) {
            MidgarLog.info(
                "brain walk verb=\(verb) value=\(value) open=\(store.openTurnID ?? "-")",
                category: .ui
            )
            let cells = collection.visibleCells.compactMap { $0 as? NeuralBrainCell }
            let openCell = cells.first { $0.brainRow.openView != nil }
            let turnID = store.openTurnID ?? store.latestTurnID
            switch verb {
            case "open":
                if let id = Int(value).flatMap({ store.turnID(atBrain: $0) }) ?? turnID, !store.isOpen(id) { toggle(id) }
            case "close":
                if let id = store.openTurnID { toggle(id) }
            case "press", "release":
                let target = cells.first { $0.brainRow.turnID == (Int(value).flatMap { store.turnID(atBrain: $0) } ?? turnID) }
                target?.brainRow.card.walkPress(down: verb == "press")
            case "openturn":
                if let number = Int(value), let id = store.turnID(atBrain: number) { toggle(id) }
            case "top":
                guard let cell = openCell ?? cells.first else { return }
                let extra = Double(value) ?? 8
                let target = cell.frame.minY - collection.adjustedContentInset.top - CGFloat(extra)
                collection.setContentOffset(CGPoint(x: 0, y: max(-collection.adjustedContentInset.top, target)), animated: false)
            case "bottom":
                let target = collection.contentSize.height - collection.bounds.height + collection.adjustedContentInset.bottom
                collection.setContentOffset(CGPoint(x: 0, y: max(0, target)), animated: false)
            case "carddump":
                let depth = Int(value) ?? 4
                for cell in cells { BrainDebug.dumpTree(cell.brainRow.card, depth: depth, max: depth) }
            case "rows": if let turnID { rows(turnID) }
            case "share": if let turnID { share(turnID) }
            case "replay":
                guard let turnID else { return }
                store.mutate(turnID) { $0.scrub(to: Double(value) ?? 0.5) }
                openCell?.brainRow.openView?.refreshAll(fromBrowse: true)
            case "prov":
                guard let turnID, let model = store.model(for: turnID) else { return }
                let tokens = model.answerTokens(in: store.answerText(for: turnID)).map(\.text)
                if let index = Int(value), tokens.indices.contains(index) {
                    store.mutate(turnID) { $0.setProvenance(token: tokens[index]) }
                    openCell?.brainRow.openView?.refreshAll(fromBrowse: true)
                }
            default:
                openCell?.brainRow.openView?.walk(verb: verb, value: value)
            }
        }
    }
#endif
