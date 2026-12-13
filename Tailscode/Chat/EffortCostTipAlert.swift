import TailscodeCore
import UIKit

/// The one-time word that a level just chosen costs clearly more, shown over whatever screen holds
/// the control it was chosen on.
@MainActor
enum EffortCostTipAlert {
    static func offer(model: String?, from old: String?, to new: String?, over view: UIView) {
        guard let notice = EffortCostTip.notice(model: model, from: old, to: new),
            let host = owner(of: view)
        else { return }
        let alert = UIAlertController(
            title: notice.title, message: notice.message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: EffortCostTip.Notice.silence, style: .default) { _ in
            EffortCostTip.silence()
        })
        alert.addAction(UIAlertAction(title: EffortCostTip.Notice.keep, style: .cancel))
        (host.presentedViewController ?? host).present(alert, animated: true)
    }

    private static func owner(of view: UIView) -> UIViewController? {
        var responder: UIResponder? = view
        while let next = responder?.next {
            if let controller = next as? UIViewController { return controller }
            responder = next
        }
        return nil
    }
}
