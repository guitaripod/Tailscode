import MidgarCore
import UIKit

/// What other apps hand this one, brought to the Home that asks where it goes.
extension AppCoordinator {
    /// Files opened with Tailscode from another app (Files' Share, Open In, a Mail attachment).
    func receive(opened urls: [URL]) {
        guard let handoff = HandoffIntake.take(opened: urls) else { return }
        deliver(handoff)
    }

    /// A share the extension could not open the app for waits in the app group; the newest one
    /// is asked about when the app next comes forward, and older ones are let go.
    func collectWaitingHandoff() {
        let waiting = HandoffDrop.waiting()
        guard let newest = waiting.first else { return }
        waiting.dropFirst().forEach { try? FileManager.default.removeItem(at: $0) }
        guard let handoff = HandoffIntake.take(drop: newest) else { return }
        deliver(handoff)
    }

    func deliver(_ handoff: Handoff) {
        guard let home else {
            MidgarLog.info("handoff kept until a server is connected", category: .lifecycle)
            pendingHandoff?.handoff.release()
            pendingHandoff = (handoff, Date())
            return
        }
        home.receive(handoff, in: window)
    }

    /// What was shared before there was a server to send it to, asked about once there is one.
    func deliverParkedHandoff() {
        guard home != nil, let parked = pendingHandoff else { return }
        pendingHandoff = nil
        guard Date().timeIntervalSince(parked.parkedAt) < HandoffDrop.freshness else {
            return parked.handoff.release()
        }
        DispatchQueue.main.async { [weak self] in self?.deliver(parked.handoff) }
    }
}
