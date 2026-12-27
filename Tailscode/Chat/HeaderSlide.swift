import UIKit

/// Slides a stack's bar up out of the window and back while leaving it where the stack put it.
///
/// `setNavigationBarHidden` takes the bar out of its window and puts it back, so every view in it
/// is told its window, its traits and its tint again and is laid out from nothing: 25 to 40 ms on
/// an M1 iPad, four frames gone at the moment a finger begins to read. Here the bar is only drawn
/// higher, and the screen under it is handed the room the bar stood in, so the page has the insets
/// it would have with no bar at all. It is the bar that moves and not what it draws, because the
/// edge the system blurs under a bar reaches as far down as the bar is seen.
@MainActor
final class HeaderSlide {
    private(set) var isAway = false
    /// The page was on its first row when the bar came back, so it is put back under the bar once
    /// the bar's room is known.
    var keepsTop = false
    private weak var bar: UINavigationBar?

    /// How far past the window's edge the bar goes, for the shadow its buttons throw.
    private static let clearance: CGFloat = 32

    /// Sends the bar over `screen` away, or brings home the one that was sent. The room it gives up
    /// is laid out inside the same movement, so what hangs under the bar goes with it.
    func move(away: Bool, over screen: UIViewController, animated: Bool) {
        guard away != isAway else { return }
        if away {
            guard let found = screen.navigationController?.navigationBar else { return }
            bar = found
        }
        isAway = away
        bar?.isUserInteractionEnabled = !away
        bar?.accessibilityElementsHidden = away
        let place = {
            self.placeBar()
            self.giveRoom(to: screen)
            screen.viewIfLoaded?.layoutIfNeeded()
        }
        guard animated else { return place() }
        UIView.animate(
            withDuration: UINavigationController.hideShowBarDuration, delay: 0,
            options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState], animations: place)
    }

    /// Reads the bar again while it is away: a turn, or a window dragged to another size, gives it
    /// another height.
    func fit(over screen: UIViewController) {
        guard isAway else { return }
        placeBar()
        giveRoom(to: screen)
    }

    private func placeBar() {
        guard let bar else { return }
        let foot = CGPoint(x: bar.center.x, y: bar.center.y + bar.bounds.height / 2)
        let lift = isAway ? (bar.superview?.convert(foot, to: nil).y ?? foot.y) + Self.clearance : 0
        let wanted = CGAffineTransform(translationX: 0, y: -lift)
        if bar.transform != wanted { bar.transform = wanted }
    }

    /// The room the bar stands in, from under the status bar down, taken out of the screen's safe
    /// area while the bar is away.
    private func giveRoom(to screen: UIViewController) {
        guard let view = screen.viewIfLoaded else { return }
        let given = screen.additionalSafeAreaInsets.top
        let system = view.safeAreaInsets.top - given
        let wanted = isAway ? min(0, (view.window?.safeAreaInsets.top ?? 0) - system) : 0
        if abs(given - wanted) > 0.5 { screen.additionalSafeAreaInsets.top = wanted }
    }
}
