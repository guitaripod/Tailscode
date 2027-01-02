import GameController
import UIKit

/// Where a row of its own may stand on the keyboard: on one that is on the glass at the foot of the
/// screen, with room left above it in the window that is written in, whether that fills the screen or shares it.
/// Beside keys of another kind, on a keyboard that floats and on a phone on its side none does. What was last
/// seen is kept, so the next box to be written in has the row from the start where one will stand and is not
/// seen losing it where none will.
@MainActor
enum KeyboardPlace {
    /// The least a keyboard on the glass is tall, which the bar shown beside hardware keys never is.
    private static let board: CGFloat = 140
    /// The least of a window that is left over a keyboard with the row on it.
    private static let room: CGFloat = 210
    private static var isOnGlass = GCKeyboard.coalesced == nil
    /// Where a window stands on its screen: how large that is, and how far down it the window begins.
    private struct Stand: Equatable {
        let screen: CGSize
        let top: CGFloat

        init?(of window: UIWindow?) {
            guard let window, let screen = window.windowScene?.screen else { return nil }
            self.screen = screen.bounds.size
            top = max(0, window.convert(window.bounds, to: screen.coordinateSpace).minY.rounded())
        }
    }

    /// Where a window stood when the keyboard was last seen to leave no room in it.
    private static var cramped: Stand?
    /// Whether the screen was wider than tall when the keyboard last said where it stands.
    private static var wasAcross: Bool?
    /// The row on the keyboard now.
    static weak var row: PowerDeckRow?
    /// How much of the keyboard is that row.
    static var reach: CGFloat { row?.reach ?? 0 }
    /// How far the keyboard last reached up the glass, without a row on it.
    private static var under: CGFloat = 0
    /// Where the keyboard was last announced while no hand was on the edge of the window.
    private static var stood: CGRect?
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
    /// then is the system's to say, so it is told by the window growing wider or narrower. One that shares the
    /// screen may do either whichever way it turns, and goes by how the keyboard last stood.
    static func turn(_ root: UIView, to size: CGSize, with turn: any UIViewControllerTransitionCoordinator) {
        guard abs(turn.targetTransform.b) > 0.5 else {
            turn.animate(alongsideTransition: nil) { _ in NotificationCenter.default.post(name: resizes, object: nil) }
            return
        }
        let traits = root.traitCollection
        let isSmall = traits.userInterfaceIdiom == .phone && (traits.horizontalSizeClass == .compact || traits.verticalSizeClass == .compact)
        guard !isSmall, let screen = root.window?.screen.bounds.size else { return }
        let long = max(screen.width, screen.height), short = min(screen.width, screen.height)
        let fills = abs(root.bounds.width * root.bounds.height - long * short) < 1
        let isAcross = fills ? size.width > root.bounds.width : wasAcross.map { !$0 } ?? (size.width > root.bounds.width)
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
        isOnGlass && box.traitCollection.verticalSizeClass != .compact
            && (cramped == nil || cramped != Stand(of: box.window)) && (KeyboardFinish.isGlassHere || spans(box.window))
    }

    /// Whether a `window` reaches from side to side of its screen, as the keyboard does. The system makes a row
    /// only as wide as the window. One that is narrower flows out onto a keyboard of glass where it ends, and only
    /// the flat slab from before iOS 26 gives it nothing to flow into.
    private static func spans(_ window: UIWindow?) -> Bool {
        guard let window, let screen = window.windowScene?.screen.bounds else { return true }
        return window.bounds.width >= screen.width - 1
    }

    /// Which ends of a row are the keyboard's own.
    struct Ends: Equatable {
        var left = true, right = true
    }

    /// Where a row under `window` ends. The keyboard is as wide as the screen and the system makes a row only as
    /// wide as the window, so one that shares the screen leaves an end of it, or both, somewhere along the keys.
    static func ends(under window: UIWindow?) -> Ends {
        guard let window, let screen = window.windowScene?.screen else { return Ends() }
        let frame = window.convert(window.bounds, to: screen.coordinateSpace)
        return Ends(left: frame.minX <= screen.bounds.minX + 1, right: frame.maxX >= screen.bounds.maxX - 1)
    }

    /// The most a keyboard that floats is wide.
    private static let floating: CGFloat = 330

    /// The `frame` of the whole keyboard where it is announced with a row on it, which is no more of it than lies over
    /// the `window` it is written in: as wide as that, or as it was a moment ago while it is being made wider or
    /// narrower, and down to its foot, however far the keys go on.
    static func whole(_ frame: CGRect, in window: UIWindow?) -> CGRect {
        guard reach > 0, let window, let screen = window.windowScene?.screen else { return frame }
        let bounds = screen.bounds, foot = window.convert(window.bounds, to: screen.coordinateSpace).maxY
        guard frame.maxY >= min(foot, bounds.maxY) - 1, frame.width > floating || abs(frame.width - window.bounds.width) < 1
        else { return frame }
        return CGRect(x: bounds.minX, y: frame.minY, width: bounds.width, height: bounds.maxY - frame.minY)
    }

    /// Whether a hand is making the `window` wider or narrower. Until it lets go the system announces the keyboard as
    /// though that grew and shrank with the picture of the window, and the keys stay where they are.
    static func isBeingSized(_ window: UIWindow?) -> Bool {
        guard #available(iOS 26, *) else { return false }
        return window?.windowScene?.effectiveGeometry.isInteractivelyResizing == true
    }

    /// How far the system has let the row on the keyboard sink, going by the frame it announces while a hand sizes
    /// the `window`: it puts the row where it says the keyboard is, and not where the keys are.
    static func slip(_ note: Notification, in window: UIWindow?) -> CGFloat {
        guard isBeingSized(window), let stood, let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
            end.minY < stood.maxY - reach - 1
        else { return 0 }
        return end.minY - stood.minY
    }

    /// Reads where the keyboard is going, and gives how far it reaches under a row `height` tall, `reach` of
    /// which it counts as its own now. Nil for one that is leaving, or between two places
    /// while the device turns or a hand sizes the window.
    static func read(_ note: Notification, for box: UIView, height: CGFloat, reach: CGFloat) -> CGFloat? {
        guard !isGliding, !isBeingSized(box.window), let screen = box.window?.windowScene?.screen.bounds,
            let told = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, !told.isEmpty,
            told.minY < screen.maxY - 1, told.width <= screen.width + 1
        else { return nil }
        let end = whole(told, in: box.window)
        if let took = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double, took > 0,
            let way = note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt
        {
            (over, curve) = (took, way)
        }
        let below = end.height - reach
        under = below
        stood = end
        wasAcross = screen.width > screen.height
        isOnGlass = below >= board && end.maxY >= screen.maxY - 1 && end.width > screen.width * 0.7
        let stand = Stand(of: box.window)
        cramped = isOnGlass && screen.height - below - height - (stand?.top ?? 0) < room ? stand : nil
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
