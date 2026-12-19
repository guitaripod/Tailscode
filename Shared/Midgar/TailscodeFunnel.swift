import CodingAgentKitApple
import MidgarCore
import TailscodeCore

/// The walk from a download to Pro as anonymous counts, so where people stop can be read instead of guessed: the steps of
/// first run and the start of the Pro week as `funnel.step`, which the registry keeps to one of each per install and files
/// under its install week, and how each checkout ended as `paywall.checkout`. Nothing leaves where signals are not
/// configured (a test host, a screenshot launch, the direct Mac build, which sells nothing: `TailscodeMidgar`). A walk
/// counts only toward this device's first machine of its own: adding a second one is no first run.
@MainActor
enum TailscodeFunnel {
    private static var noted: Set<MidgarSignal.FunnelStep> = []

    /// Whether this device has no machine of its own saved yet: read as a walk begins, since the walk saves one.
    static var isFirstMachine: Bool {
        !savedMachines.contains { !$0.id.hasPrefix(DemoWorld.profilePrefix) }
    }

    /// A plan of a live first-run walk came on screen: the walk was opened, and whatever its machine has proved.
    static func walked(_ plan: FirstRunPlan) {
        note(.companionSetupOpened)
        plan.milestones.map(step).forEach(note)
    }

    static func commandCopied() {
        guard isFirstMachine else { return }
        note(.companionCommandCopied)
    }

    static func proWeekStarted() { note(.trialStarted) }

    static func checkout(_ outcome: MidgarSignal.Outcome, product: String) {
        Task { await MidgarSignals.shared?.send(.paywallCheckout(outcome: outcome, product: product)) }
    }

    private static func note(_ step: MidgarSignal.FunnelStep) {
        guard noted.insert(step).inserted else { return }
        Task { await MidgarSignals.shared?.send(.funnelStep(step: step)) }
    }

    private static var savedMachines: [ConnectionProfile] {
        #if os(macOS)
            ServerDirectory.shared.savedProfiles
        #else
            ConnectionController.shared.savedProfiles
        #endif
    }

    private static func step(_ milestone: FirstRunMilestone) -> MidgarSignal.FunnelStep {
        switch milestone {
        case .found: .companionFound
        case .paired: .companionPaired
        case .failed: .companionPairFailed
        }
    }
}
