import TailscodeCore
import UIKit

extension ColosseumViewController: PadHost {
    var padContext: PadContext { .colosseum }

    var padCan: Set<PadAction> {
        var can: Set<PadAction> = [.back]
        if padAgent != nil { can.insert(.openChat) }
        if padDenial != nil { can.insert(.deny) }
        return can
    }

    func padRun(_ action: PadAction) -> Bool {
        stir()
        switch action {
        case .back: leave()
        case .openChat:
            guard let padAgent else { return false }
            openChat(padAgent.agent)
        case .deny:
            guard let padDenial else { return false }
            press(padDenial)
        default: return false
        }
        return true
    }

    /// The control the ring stands on, or the one it belongs with.
    private var padControl: ColosseumControl? {
        guard case .control(let button)? = PadDriver.shared.standing?.kind else { return nil }
        return (button as? ColosseumButton)?.control
    }

    private var padAgent: ColosseumControl? { padControl.flatMap { $0.agent.isEmpty ? nil : $0 } }

    /// The refusal of the agent the ring is with, or the only one there is.
    private var padDenial: ColosseumControl? {
        let denials = world.controls.filter { $0.kind == .deny }
        return denials.first { $0.agent == padControl?.agent } ?? (denials.count == 1 ? denials.first : nil)
    }
}

extension TerminalViewController: PadHost {
    var padContext: PadContext { .terminal }
    var padCan: Set<PadAction> { [.enter, .interrupt, .tab, .escape, .write] }

    func padRun(_ action: PadAction) -> Bool {
        switch action {
        case .enter: terminal.padPress(.press(.enter))
        case .interrupt: terminal.padPress(.interrupt)
        case .tab: terminal.padPress(.press(.tab))
        case .escape: terminal.padPress(.press(.escape))
        case .write: _ = terminal.becomeFirstResponder()
        default: return false
        }
        return true
    }

    func padSteer(_ way: PadDirection) -> Bool {
        switch way {
        case .up: terminal.padPress(.press(.arrowUp))
        case .down: terminal.padPress(.press(.arrowDown))
        case .left: terminal.padPress(.press(.arrowLeft))
        case .right: terminal.padPress(.press(.arrowRight))
        }
        return true
    }
}
