import UIKit

/// A video file handed to whatever the phone wants to do with it.
@MainActor
enum ClipExport {
    static func share(_ url: URL, from presenter: UIViewController, source: UIView?) {
        let presenter = presenter.frontmostPresented
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = source ?? presenter.view
        sheet.popoverPresentationController?.sourceRect =
            source?.bounds ?? CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        presenter.present(sheet, animated: true)
    }
}

extension UIViewController {
    /// The controller a new sheet can actually be presented from. A controller that is already
    /// presenting something — an alert, another sheet, the system player — refuses a second
    /// presentation without a word, so the answer is whatever sits on top of the chain.
    var frontmostPresented: UIViewController {
        var top = self
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
