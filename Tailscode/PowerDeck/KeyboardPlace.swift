import GameController
import UIKit

/// Where a row of its own may stand on the keyboard: on one that is on the glass at the foot of the
/// screen, with room left above it. Beside keys of another kind, on a keyboard that floats and on a phone
/// on its side none does. What was last seen is kept, so the next box to be written in has the row from
/// the start where one will stand and is not seen losing it where none will.
@MainActor
enum KeyboardPlace {
    /// The least a keyboard on the glass is tall, which the bar shown beside hardware keys never is.
    private static let board: CGFloat = 140
    /// The least of the screen that is left over a keyboard with the row on it.
    private static let room: CGFloat = 210
    private static var isOnGlass = GCKeyboard.coalesced == nil
    /// The screen the keyboard was last seen to leave no room on.
    private static var cramped: CGSize?

    /// Whether a row has a place on the keyboard `box` is written on.
    static func isOffered(to box: UIView) -> Bool {
        isOnGlass && box.traitCollection.verticalSizeClass != .compact
            && (cramped == nil || cramped != box.window?.windowScene?.screen.bounds.size)
    }

    /// Reads where the keyboard is going, and gives how far it reaches under a row of its own `height`,
    /// which it counts as its own while the row `isWorn`. Nil for one that is leaving, or between two places
    /// while the device turns.
    static func read(_ note: Notification, for box: UIView, height: CGFloat, isWorn: Bool) -> CGFloat? {
        guard let screen = box.window?.windowScene?.screen.bounds,
            let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, !end.isEmpty,
            end.minY < screen.maxY - 1, end.width <= screen.width + 1
        else { return nil }
        let below = end.height - (isWorn ? height : 0)
        isOnGlass = below >= board && end.maxY >= screen.maxY - 1 && end.width > screen.width * 0.7
        cramped = isOnGlass && screen.height - below - height < room ? screen.size : nil
        return below
    }

    /// Takes a keyboard with keys of its own coming or going as word of where the next one stands.
    static func noteHardware(connected: Bool) { isOnGlass = !connected }
}
