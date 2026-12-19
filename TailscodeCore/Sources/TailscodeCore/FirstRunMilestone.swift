import Foundation

/// How far a walk through first run has come, carried on the plan it shows so a client can count the walk without
/// reading its own screen: the machine reached, the machine saved, or the machine or the save turned down on the way.
/// A Claude account that is signed out is no failure of the pairing, and opening a machine this device already had is
/// no pairing.
public enum FirstRunMilestone: String, Sendable, CaseIterable {
    case found
    case paired
    case failed

    static func reached(by state: FirstRunState) -> Set<FirstRunMilestone> {
        var reached: Set<FirstRunMilestone> = []
        switch state.machine {
        case .found, .holdsKey: reached.insert(.found)
        case .failed: reached.insert(.failed)
        case .idle, .looking: break
        }
        switch state.connection {
        case .saved where state.outcome == nil:
            reached.formUnion([.found, .paired])
        case .saving, .saved:
            reached.insert(.found)
        case .failed:
            reached.insert(.failed)
        case .notYet:
            break
        }
        return reached
    }
}
