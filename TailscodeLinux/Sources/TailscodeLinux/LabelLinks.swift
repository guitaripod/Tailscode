import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The links in a label that are the app's own and never the browser's: a mark Clean left on a
/// reply, and a chat somebody named, which opens here.
enum LabelLinks {
    /// How a Clean mark's address begins, kept for the life of the app because every label reads it.
    nonisolated(unsafe) static let cleanScheme: UnsafePointer<CChar> = UnsafePointer(strdup(CleanMark.scheme + ":")!)

    /// Set once, before the first of them is drawn.
    static let installed: Void = {
        tailscode_label_set_link_hook { uri in
            guard let uri, let address = URL(string: String(cString: uri)) else { return 0 }
            if CleanMark.owns(address) {
                CleanMark.press(address)
                return 1
            }
            guard let sessionID = PeerChatRef.sessionID(in: address) else { return 0 }
            Gtk.onMain { mainWindow?.openSession(withID: sessionID) }
            return 1
        }
    }()
}
