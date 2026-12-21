import Foundation

/// How far a walk through first run has come, carried on the plan it shows so a client can count the walk without
/// reading its own screen: this device off the tailnet and then on it, the machine reached, the machine saved, or the
/// machine or the save turned down on the way, and then whether an agent on the saved machine can take a chat, waits on
/// a Claude sign-in, or is missing altogether. A Claude account that is signed out is no failure of the pairing, and
/// opening a machine this device already had is no pairing.
public enum FirstRunMilestone: String, Sendable, CaseIterable {
    case tailnetMissing
    case tailnetJoined
    case found
    case paired
    case failed
    case agentReady
    case agentSignedOut
    case agentMissing

    static func reached(by state: FirstRunState) -> Set<FirstRunMilestone> {
        var reached = tailnet(state)
        switch state.machine {
        case .found, .holdsKey: reached.insert(.found)
        case .failed where state.machineFailureIsSettled: reached.insert(.failed)
        case .idle, .looking, .failed: break
        }
        switch state.connection {
        case .saved where state.outcome == nil:
            reached.formUnion([.found, .paired])
            reached.formUnion(agent(state))
        case .saving, .saved:
            reached.insert(.found)
        case .failed:
            reached.insert(.failed)
        case .notYet:
            break
        }
        return reached
    }

    /// The failure the walk shows now, by its cause, so a client can count why pairings fail.
    static func failure(of state: FirstRunState) -> ConnectDiagnosis.Cause? {
        if case .failed(let diagnosis) = state.connection { return diagnosis.cause }
        if case .failed(let diagnosis) = state.machine, state.machineFailureIsSettled { return diagnosis.cause }
        return nil
    }

    private static func tailnet(_ state: FirstRunState) -> Set<FirstRunMilestone> {
        guard state.tailnetWasMissing else { return [] }
        return state.tailscale?.isUp == true ? [.tailnetMissing, .tailnetJoined] : [.tailnetMissing]
    }

    private static func agent(_ state: FirstRunState) -> Set<FirstRunMilestone> {
        switch state.claude {
        case .signedIn, .cannotSay: return [.agentReady]
        case .signedOut: return [.agentSignedOut]
        case .absent where state.hostsAnAgent: return [.agentReady]
        case .absent where !state.isAddingAgents: return [.agentMissing]
        case .absent, .notAsked, .checking: return []
        }
    }
}
