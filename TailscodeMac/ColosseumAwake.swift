import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import TailscodeCore

/// The one power assertion the Colosseum holds: the display does not go to sleep while the world is
/// on screen and its style asks for that, and it is let go the moment either ends. Never held for a
/// world nobody can see.
@MainActor
final class ColosseumAwake {
    private var assertion = IOPMAssertionID(0)
    private(set) var isHeld = false

    isolated deinit {
        if isHeld { IOPMAssertionRelease(assertion) }
    }

    /// Whether this Mac is running on mains power; a Mac with no battery always is.
    static func onMains() -> Bool {
        guard let kind = IOPSGetProvidingPowerSourceType(nil)?.takeUnretainedValue() else { return true }
        return (kind as String) == "AC Power"
    }

    static func allows(_ style: ColosseumStyle, onMains: Bool = ColosseumAwake.onMains()) -> Bool {
        switch style.keepAwake {
        case .always: return true
        case .whileCharging: return onMains
        case .never: return false
        }
    }

    func hold(_ wanted: Bool) {
        if wanted, !isHeld {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                "PreventUserIdleDisplaySleep" as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                Localized.text("The Colosseum is on screen") as CFString, &id)
            guard result == kIOReturnSuccess else { return }
            assertion = id
            isHeld = true
        } else if !wanted, isHeld {
            IOPMAssertionRelease(assertion)
            assertion = IOPMAssertionID(0)
            isHeld = false
        }
    }
}
