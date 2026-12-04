import MidgarCore
import TailscodeCore
import UIKit

/// The Pro gate on adding a machine, met at the press that starts the addition rather than at the save that ends
/// it, so the checklist is never filled in only to be tolled at its last step.
///
/// The first server is free forever; additional saved servers are the Pro gate, counted over every saved server,
/// resting ones included and those waiting for the move to one server left out, since the move puts a server in
/// their place. A gated copy meets the Pro sheet, and `proceed` runs once Pro is open, by the week or a
/// purchase, so adding the server carries on where it stopped.
@MainActor
enum ServerAddition {
    static func request(from presenter: UIViewController, proceed: @escaping () -> Void) {
        let realProfiles = ConnectionController.shared.countedProfiles
        guard !ProAccess.shared.hasProAccess, !realProfiles.isEmpty else {
            proceed()
            return
        }
        MidgarLog.info(
            "server addition: free copy with \(realProfiles.count) saved, opening Pro", category: .connection)
        ProUpgradeViewController.present(from: presenter, placement: .limit, onAccess: proceed)
    }
}
