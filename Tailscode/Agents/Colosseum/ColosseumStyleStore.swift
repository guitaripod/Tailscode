import Foundation
import TailscodeCore

/// Where the Colosseum's style lives on this device: one JSON text in `UserDefaults`, never in
/// iCloud, so each screen keeps it the way it is watched. A change is posted for the ones that are
/// open, and they follow underneath whoever is editing it. The key is the one the wall before it
/// kept its style under, so what a person had chosen there stands.
@MainActor
enum ColosseumStyleStore {
    static let didChange = Notification.Name("tailscode.colosseumStyle.didChange")
    private static let key = "agentsWatchStyle"
    /// The room that was looked into before the raid was asked for.
    private static var before = ColosseumRoom.hunt

    /// What the person chose.
    static var current: ColosseumStyle { ColosseumStyle.decoded(UserDefaults.standard.string(forKey: key)) }

    /// The same as it can be shown: while the raid is still on its way to this device the room before it stays.
    static var shown: ColosseumStyle {
        var style = current
        if style.room == .raid, !RaidArrival.shared.isHere { style.room = before }
        return style
    }

    static func save(_ style: ColosseumStyle) {
        let was = current
        guard style != was else { return }
        if was.room != .raid { before = was.room }
        UserDefaults.standard.set(style.encoded(), forKey: key)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
