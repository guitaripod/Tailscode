import SafariServices
import UIKit

/// Opens a web address the way the phone would anywhere else: an app that claims it (GitHub,
/// YouTube, a store) takes it, and any other page opens in a browser sheet over the app.
///
/// A browser sheet never hands an address to its app, so a pull request opened from a chat landed
/// in a signed-out web page while the GitHub app sat installed beside it.
@MainActor
enum WebLink {
    static func open(_ url: URL, from presenter: UIViewController) {
        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { [weak presenter] opened in
            guard !opened, let presenter else { return }
            presenter.frontmostPresented.present(SFSafariViewController(url: url), animated: true)
        }
    }

    /// The same, from a view that is on screen, for a control inside a cell.
    static func open(_ url: URL, from view: UIView) {
        guard let root = view.window?.rootViewController else {
            UIApplication.shared.open(url)
            return
        }
        open(url, from: root)
    }
}
