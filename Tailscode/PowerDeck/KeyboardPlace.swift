import GameController
import UIKit

/// Where a row of its own may stand on the keyboard: on one that is on the glass at the foot of the
/// screen, with room left above it, under a window as wide as the screen. Beside keys of another kind, on a
/// keyboard that floats, on a phone on its side and in a window that shares the screen none does. What was last
/// seen is kept, so the next box to be written in has the row from the start where one will stand and is not
/// seen losing it where none will.
@MainActor
enum KeyboardPlace {
    /// The least a keyboard on the glass is tall, which the bar shown beside hardware keys never is.
    private static let board: CGFloat = 140
    /// The least of the screen that is left over a keyboard with the row on it.
    private static let room: CGFloat = 210
    private static var isOnGlass = GCKeyboard.coalesced == nil
    /// The screen the keyboard was last seen to leave no room on.
    private static var cramped: CGSize?
    /// The row on the keyboard now.
    static weak var row: PowerDeckRow?
    /// How much of the keyboard is that row.
    static var reach: CGFloat { row?.reach ?? 0 }
    /// How far the keyboard last reached up the glass, without a row on it.
    private static var under: CGFloat = 0
    /// How long the keyboard last took to come or go, and on what curve.
    private static var over = 0.383, curve: UInt = 7

    /// A turn of a device that has room for the row either way up, and the screen it turns to.
    struct Turn {
        let screen: CGSize
        let coordinator: any UIViewControllerTransitionCoordinator
    }

    /// Tells whatever stands on the keyboard of a `Turn`. A phone that has no room for the row on its side says
    /// it by its height class, in time for the layout of the other side.
    static let turns = Notification.Name("KeyboardPlace.turns")

    /// Says so where the window `root` fills turns to `size` with the device. Whether the screen has turned by
    /// then is the system's to say, so it is told by the window growing wider or narrower.
    static func turn(_ root: UIView, to size: CGSize, with turn: any UIViewControllerTransitionCoordinator) {
        guard abs(turn.targetTransform.b) > 0.5 else {
            turn.animate(alongsideTransition: nil) { _ in NotificationCenter.default.post(name: resizes, object: nil) }
            return
        }
        let traits = root.traitCollection
        let isSmall = traits.userInterfaceIdiom == .phone && (traits.horizontalSizeClass == .compact || traits.verticalSizeClass == .compact)
        guard !isSmall, let screen = root.window?.screen.bounds.size else { return }
        let long = max(screen.width, screen.height), short = min(screen.width, screen.height)
        let isAcross = size.width > root.bounds.width
        NotificationCenter.default.post(
            name: turns,
            object: Turn(screen: CGSize(width: isAcross ? long : short, height: isAcross ? short : long), coordinator: turn))
    }

    /// Tells whatever stands on the keyboard that the window has another size on a device that did not turn.
    static let resizes = Notification.Name("KeyboardPlace.resizes")

    /// Whether a keyboard this tall is one of keys, and not the bar that is left of it beside a keyboard with
    /// keys of its own.
    static func isWhole(_ height: CGFloat) -> Bool { height - reach >= board }

    /// How tall the keyboard last stood on a screen of this size, without a row on it, kept between launches. A
    /// phone nobody has written on sideways yet is told what Apple's measures there.
    static func height(on screen: CGSize) -> CGFloat? {
        if let known = heights[name(of: screen)] { return CGFloat(known) }
        guard screen.width > screen.height, UIDevice.current.userInterfaceIdiom == .phone else { return nil }
        if #available(iOS 27, *) { return 224 }
        return 208
    }

    /// Tells whatever stands on the keyboard that it has turned before the device has: everything on it stays
    /// where it is, and the row, which the system takes along, goes out of sight.
    static let strays = Notification.Name("KeyboardPlace.strays")

    /// Whether a keyboard this tall stands as it would on the other side of the `screen`, stretched to this one.
    /// For a moment it does when it turns before the app is told to.
    static func isStray(_ height: CGFloat, on screen: CGSize) -> Bool {
        guard let other = heights[name(of: CGSize(width: screen.height, height: screen.width))] else { return false }
        return abs(height - reach - CGFloat(other) * screen.height / screen.width) < 1
    }

    static func note(height: CGFloat, on screen: CGSize) {
        guard height >= board, heights[name(of: screen)] != Double(height) else { return }
        heights[name(of: screen)] = Double(height)
    }

    /// The heights by screen, for this version of the system alone.
    private static var heights: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: heightsKey) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: heightsKey) }
    }
    private static let heightsKey = "keyboard.heights.\(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)"
    private static func name(of screen: CGSize) -> String { "\(Int(screen.width))x\(Int(screen.height))" }

    /// Whether a row has a place on the keyboard `box` is written on.
    static func isOffered(to box: UIView) -> Bool {
        isOnGlass && spans(box.window) && box.traitCollection.verticalSizeClass != .compact
            && (cramped == nil || cramped != box.window?.windowScene?.screen.bounds.size)
    }

    /// Whether a `window` reaches from side to side of its screen, as the keyboard does. The system makes a row
    /// only as wide as the window, which would leave it on a part of the keys.
    private static func spans(_ window: UIWindow?) -> Bool {
        guard let window, let screen = window.windowScene?.screen.bounds else { return true }
        return window.bounds.width >= screen.width - 1
    }

    /// Whether a keyboard this `wide` runs from side to side of the `screen`. One with a row on it is announced
    /// as wide as the window it is written in, however wide its keys are.
    private static func runsAcross(_ wide: CGFloat, of screen: CGRect, in window: UIWindow?) -> Bool {
        wide > screen.width * 0.7 || (reach > 0 && window.map { abs($0.bounds.width - wide) < 1 } == true)
    }

    /// Reads where the keyboard is going, and gives how far it reaches under a row `height` tall, `reach` of
    /// which it counts as its own now. Nil for one that is leaving, or between two places
    /// while the device turns.
    static func read(_ note: Notification, for box: UIView, height: CGFloat, reach: CGFloat) -> CGFloat? {
        guard !isGliding, let screen = box.window?.windowScene?.screen.bounds,
            let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, !end.isEmpty,
            end.minY < screen.maxY - 1, end.width <= screen.width + 1
        else { return nil }
        if let took = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double, took > 0,
            let way = note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt
        {
            (over, curve) = (took, way)
        }
        let below = end.height - reach
        under = below
        isOnGlass = below >= board && end.maxY >= screen.maxY - 1 && runsAcross(end.width, of: screen, in: box.window)
        cramped = isOnGlass && screen.height - below - height < room ? screen.size : nil
        return below
    }

    /// Whether the keyboard says it is on its way out, or has only the row left on the glass.
    static func isLeaving(_ frame: CGRect, on screen: CGRect) -> Bool { frame.minY >= screen.maxY - reach - 1 }

    /// Whether something holds the keyboard lower than it stands, where `keys` of it are left in sight.
    static func isPulled(to keys: CGFloat) -> Bool { keys < under - 1 }

    /// Whether a row is on its way in or out. What the keyboard announces meanwhile is where it stood before.
    private static var isGliding = false

    /// Brings `row` out from behind the keyboard, or takes it back there, as the keyboard itself comes and goes,
    /// with whatever stands on it.
    static func glide(_ row: PowerDeckRow, out isOut: Bool, on screen: CGRect, then done: @escaping () -> Void) {
        isGliding = true
        defer { isGliding = false }
        pace({
            row.come(out: isOut)
            if isOnGlass { KeyboardTopGuide.move(to: screen.maxY - under - row.reach) }
        }, then: done)
    }

    /// Runs `moves` in the time and on the curve the keyboard comes and goes.
    static func pace(_ moves: @escaping () -> Void, then done: @escaping () -> Void = {}) {
        UIView.animate(
            withDuration: over, delay: 0, options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState],
            animations: moves, completion: { _ in done() })
    }

    /// Takes a keyboard with keys of its own coming or going as word of where the next one stands.
    static func noteHardware(connected: Bool) { isOnGlass = !connected }
}
