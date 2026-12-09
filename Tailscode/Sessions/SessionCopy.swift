import TailscodeCore
import UIKit

/// A chat's id, taken away as text: what a person pastes into a bug report, a `curl` or another
/// client, and the one item the desktops' own row menus already offer.
@MainActor
enum SessionCopy {
    static func sessionID(_ id: String) -> UIAction {
        UIAction(
            title: String(localized: "Copy session ID"), subtitle: id,
            image: UIImage(systemName: "doc.on.doc")
        ) { _ in
            UIPasteboard.general.string = id
            Theme.Haptics.success()
        }
    }
}
