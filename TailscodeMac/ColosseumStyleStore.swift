import Foundation
import TailscodeCore

/// Where the Colosseum's style lives on this Mac: one JSON text in its preferences, never in iCloud,
/// so each screen keeps it the way it is watched. A change is posted for the one that is open, which
/// follows underneath whoever is editing it. The key is the one the wall before it kept its style
/// under, so what a person had chosen there stands.
@MainActor
enum ColosseumStyleStore {
    static let key = "agentsWatchStyle"
    static let didChange = Notification.Name("tailscode.mac.colosseumStyle.didChange")

    static var current: ColosseumStyle { ColosseumStyle.decoded(UserDefaults.standard.string(forKey: key)) }

    static func save(_ style: ColosseumStyle) {
        guard style != current else { return }
        UserDefaults.standard.set(style.encoded(), forKey: key)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
