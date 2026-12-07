import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Servers: every machine this app talks to, each a section of its own, and the form that adds
/// one. It was a window of its own beside Settings; it is a page of Settings now, so a machine's
/// cores, its software and its password sit one sidebar row away from the rest of the app's
/// choices instead of behind a second window.
enum SettingsServersPage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let manager = ServerManager(onChanged: context.onServersChanged)
        manager.onToast = { words in context.toast(words) }
        manager.build(on: page)
        current.manager = manager
    }

    /// The manager drawing the page now, for a harness that opens every machine at once.
    static var manager: ServerManager? { current.manager }

    private static let current = Current()

    private final class Current: @unchecked Sendable {
        weak var manager: ServerManager?
    }
}
