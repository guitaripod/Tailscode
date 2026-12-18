import MidgarCore
import TailscodeCore
import UIKit

/// The one door every send, approval, answer and new chat on the phone goes through (`ProSteering`, D48, D58). A copy
/// that may steer goes straight on, and while its Pro week runs the steer spends the day. A copy that never had its week
/// starts it at its first steer and goes on. After the week the Pro sheet opens, led by steering, and what was asked for
/// runs once Pro is open.
@MainActor
enum SteerGate {
    static var isOpen: Bool { ProAccess.shared.canSteer || (ConnectionController.shared.isDemoMode && !demoIsGated) }

    /// `TAILSCODE_STEERING=gated-demo` stages a gated copy whose demo world is gated too, so the gate can be seen and
    /// photographed on the scripted machines without a server of its own.
    private static var demoIsGated: Bool {
        #if DEBUG
            ProcessInfo.processInfo.environment["TAILSCODE_STEERING"] == "gated-demo"
        #else
            false
        #endif
    }

    /// Whether a steer may go ahead now, starting the week of a copy that never had one. For callers with no screen to hang
    /// the Pro sheet from: a notification reply, Siri, a control. `driving` is car mode's word that the car is moving,
    /// which lets the steer through on any copy without spending a day of the week (D61).
    static func mayProceed(driving: Bool = false) -> Bool {
        if driving, !isOpen, ProAccess.shared.canSteer(driving: true) {
            MidgarLog.info("steer: free while driving", category: .commerce)
            return true
        }
        if isOpen {
            if !ConnectionController.shared.isDemoMode { ProAccess.shared.noteProWeekUse() }
            return true
        }
        guard ProAccess.shared.canStartProWeek else { return false }
        let servers = ConnectionController.shared.savedProfiles.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }.count
        guard ProAccess.shared.startProWeek(servers: servers) else { return false }
        MidgarLog.info("steer: the first steer started the Pro week", category: .commerce)
        return true
    }

    /// Whether a control that steers wears the lock now: the week is spent and Pro is not held. A copy that can still
    /// start its week shows the ordinary face, since its first steer goes through.
    static var showsLock: Bool { !isOpen && !ProAccess.shared.canStartProWeek }

    /// Whether the caller may go on with its steer now, starting the week of a copy that never had one. When it may not,
    /// Pro opens over `presenter` (the frontmost screen when nil), grown out of `source`, and `action` runs once Pro is
    /// open: every caller passes itself, so the steer that was turned down goes through then. `action` never runs on the
    /// way in, which is what keeps a caller that hands itself over from calling itself forever.
    @discardableResult
    static func steer(
        from presenter: UIViewController? = nil, lead: ProUpgradeViewController.Lead = .steer, source: UIView? = nil,
        _ action: @escaping () -> Void
    ) -> Bool {
        if mayProceed() { return true }
        MidgarLog.info("steer: refused, opening Pro", category: .commerce)
        guard let host = presenter.map(frontmost) ?? frontmostScreen else { return false }
        guard host is UIAlertController, let below = host.presentingViewController else {
            ProUpgradeViewController.present(
                from: host, lead: lead, placement: .feature, source: source, onAccess: action)
            return false
        }
        host.dismiss(animated: true) {
            ProUpgradeViewController.present(from: below, lead: lead, placement: .feature, onAccess: action)
        }
        return false
    }

    /// The screen on top of everything `controller` presents, which is where a sheet can hang.
    private static func frontmost(_ controller: UIViewController) -> UIViewController {
        var top = controller
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }

    private static var frontmostScreen: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.keyWindow ?? scenes.first?.keyWindow
        return window?.rootViewController.map(frontmost)
    }
}

/// A steer refused where no Pro sheet can open: a notification's reply or approval, Siri, a control. Its description is
/// what the person reads there.
struct SteerRefused: LocalizedError {
    var errorDescription: String? { ProSteering.requirement }
}
