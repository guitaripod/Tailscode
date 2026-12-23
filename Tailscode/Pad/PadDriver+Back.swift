import TailscodeCore
import UIKit

/// The way back: whatever is in front goes first, as it would for a finger, and nothing is closed that a
/// finger could not close.
extension PadDriver {
    private var search: UISearchController? {
        PadScreens.leaves(of: sight.front).lazy.compactMap(\.navigationItem.searchController).first(where: \.isActive)
    }

    private var stack: UINavigationController? {
        let leaves = PadScreens.leaves(of: sight.front)
        let here = sight.thing(flight.name).flatMap { PadScreens.leaf(of: $0.view, among: leaves) } ?? leaves.last
        let own = here?.navigationController.flatMap { $0.viewControllers.count > 1 ? $0 : nil }
        return own ?? leaves.reversed().lazy.compactMap(\.navigationController).first { $0.viewControllers.count > 1 }
    }

    var canGoBack: Bool {
        if sight.writing != nil || search != nil || stack != nil { return true }
        if let alert = sight.front as? UIAlertController { return alert.actions.contains { $0.style == .cancel } }
        return sight.isSheet || app?.padCan.contains(.back) == true
    }

    func goBack() {
        hub.rumble(.press, strength: 0.7)
        if let app, app.padCan.contains(.back), app.padRun(.back) { return }
        for host in hosts where host.padCan.contains(.back) && host.padRun(.back) { return }
        if let search {
            search.isActive = false
        } else if sight.writing != nil {
            window?.endEditing(true)
        } else if let alert = sight.front as? UIAlertController {
            cancel(alert)
        } else if let stack, stack.transitionCoordinator == nil {
            stack.popViewController(animated: true)
        } else if sight.isSheet, let front = sight.front {
            close(front)
        }
    }

    private func cancel(_ alert: UIAlertController) {
        let cancel = sight.things.first {
            if case .alert(_, let action) = $0.kind { return action.style == .cancel }
            return false
        }
        guard let cancel else { return }
        _ = PadPresser.press(cancel, in: sight)
    }

    /// Closes what is presented the way pulling it down does, which it may refuse or ask about first.
    private func close(_ sheet: UIViewController) {
        guard !sheet.isBeingDismissed, !sheet.isBeingPresented else { return }
        let presentation = sheet.presentationController
        let keeper = presentation?.delegate
        if let presentation, sheet.isModalInPresentation || keeper?.presentationControllerShouldDismiss?(presentation) == false {
            keeper?.presentationControllerDidAttemptToDismiss?(presentation)
            return
        }
        if let presentation { keeper?.presentationControllerWillDismiss?(presentation) }
        sheet.dismiss(animated: true) {
            if let presentation { keeper?.presentationControllerDidDismiss?(presentation) }
        }
    }
}
