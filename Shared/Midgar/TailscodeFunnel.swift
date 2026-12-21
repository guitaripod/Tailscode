import CodingAgentKitApple
import MidgarCore
import TailscodeCore

/// The walk from a download to Pro as anonymous counts, so where people stop can be read instead of guessed: the steps of
/// first run (the demo taken instead, this device off the tailnet and joining it, the machine found and saved, and
/// whether its agent can take a chat, waits on a Claude sign-in or is missing) and the start of the Pro week as
/// `funnel.step`, which the registry keeps to one of each per install and files under its install week, why a pairing
/// failed as `error.hit` in the setup domain, and how each checkout ended as `paywall.checkout`. Nothing leaves where
/// signals are not configured (a test host, a screenshot launch, the direct Mac build, which sells nothing:
/// `TailscodeMidgar`). The steps of a walk count only toward this device's first machine of its own, since adding a second
/// one is no first run; why a pairing failed counts on every walk.
@MainActor
enum TailscodeFunnel {
    private static var noted: Set<MidgarSignal.FunnelStep> = []
    private static var failures: Set<ConnectDiagnosis.Cause> = []

    /// Whether this device has no machine of its own saved yet: read as a walk begins, since the walk saves one.
    static var isFirstMachine: Bool {
        !savedMachines.contains { !$0.id.hasPrefix(DemoWorld.profilePrefix) }
    }

    /// A plan of a live first-run walk came on screen: the walk was opened, whatever its machine has proved, and why it
    /// fails when it does. `firstMachine` is ``isFirstMachine`` read as the walk began.
    static func walked(_ plan: FirstRunPlan, firstMachine: Bool) {
        if firstMachine {
            note(.companionSetupOpened)
            plan.milestones.map(step).forEach(note)
        }
        if let cause = plan.failure { fail(cause) }
    }

    /// The demo was taken from first run instead of a machine of one's own.
    static func demoOpened() { note(.demoOpened) }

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

    /// Counted once a launch for each cause: `error.hit` keeps it to once a day for the install anyway, and the plan
    /// shows the same failure again on every change until it is fixed.
    private static func fail(_ cause: ConnectDiagnosis.Cause) {
        guard failures.insert(cause).inserted else { return }
        MidgarLog.failure(.setup, code(cause), "first run: \(cause.rawValue)", category: .connection)
    }

    private static func step(_ milestone: FirstRunMilestone) -> MidgarSignal.FunnelStep {
        switch milestone {
        case .tailnetMissing: .companionTailnetMissing
        case .tailnetJoined: .companionTailnetJoined
        case .found: .companionFound
        case .paired: .companionPaired
        case .failed: .companionPairFailed
        case .agentReady: .companionAgentReady
        case .agentSignedOut: .companionAgentSignedOut
        case .agentMissing: .companionAgentMissing
        }
    }

    /// The fixed code a cause is counted under. The log line beside it keeps the cause itself on the device.
    private static func code(_ cause: ConnectDiagnosis.Cause) -> MidgarSignal.FaultCode {
        switch cause {
        case .offTailnet: .offline
        case .noAnswer, .localNetwork: .timeout
        case .refused: .refused
        case .tailnetOnly, .passwordMissing, .passwordRejected: .denied
        case .nameNotResolved: .notFound
        case .notAnAgent, .https: .unsupported
        case .needsPro: .payment
        case .saveFailed, .other: .unknown
        }
    }
}
