import AppKit
import MidgarCore
import TailscodeCore

/// The one door every send, approval, answer and new chat on the Mac goes through (`ProSteering`, D48, D58). A copy that
/// may steer goes straight on, and while its Pro week runs the steer spends the day. A copy that never had its week
/// starts it at its first steer and goes on. After the week the Pro window opens, and what was asked for runs once Pro
/// is open.
@MainActor
enum SteerGate {
    private static var proWindow: ProWindowController?

    static var isOpen: Bool { ProAccess.shared.canSteer || ServerDirectory.shared.isDemoMode }

    /// Whether a control that steers wears the lock now: the week is spent and Pro is not held.
    static var showsLock: Bool { !isOpen && !ProAccess.shared.canStartProWeek }

    /// Whether a steer may go ahead now, starting the week of a copy that never had one. For callers with no window to
    /// open: a notification's button.
    static func mayProceed() -> Bool {
        if isOpen {
            if !ServerDirectory.shared.isDemoMode { ProAccess.shared.noteProWeekUse() }
            return true
        }
        guard ProAccess.shared.canStartProWeek else { return false }
        let servers = ServerDirectory.shared.savedProfiles.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }.count
        guard ProAccess.shared.startProWeek(servers: servers) else { return false }
        MidgarLog.info("steer: the first steer started the Pro week", category: .commerce)
        return true
    }

    /// Whether the caller may go on with its steer now, starting the week of a copy that never had one. When it may not,
    /// the Pro window opens and `action` runs once Pro is open: every caller passes itself, so the steer that was turned
    /// down goes through then. `action` never runs on the way in, which is what keeps a caller that hands itself over
    /// from calling itself forever.
    @discardableResult
    static func steer(_ action: @escaping @MainActor () -> Void) -> Bool {
        if mayProceed() { return true }
        MidgarLog.info("steer: refused, opening Pro", category: .commerce)
        if proWindow == nil { proWindow = ProWindowController() }
        proWindow?.present(placement: .feature, onAccess: action)
        return false
    }
}

/// A steer refused where no Pro window can open. Its description is what the person reads there.
struct SteerRefused: LocalizedError {
    var errorDescription: String? { ProSteering.requirement }
}
