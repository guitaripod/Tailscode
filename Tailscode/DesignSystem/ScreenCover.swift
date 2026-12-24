import UIKit

/// Whether something opaque stands over a whole window, so what is under it has nobody to be drawn for.
///
/// A picture opened out of a chat covers it to the last pixel, and the chat went on underneath: every
/// scrap of a streaming answer built the transcript again and laid its running card out, 10 to 20 ms of
/// the main thread at a time, and each of those was a frame missing from the pinch above it. What covers
/// a window says so here, and what is under it draws once when it is seen again. A cover counts only
/// while its view is in the window, so one that is gone can never leave a screen waiting.
@MainActor
final class ScreenCover {
    static let shared = ScreenCover()
    /// Something stopped covering a window.
    static let didLift = Notification.Name("ScreenCover.didLift")

    private let covers = NSHashTable<UIViewController>.weakObjects()

    func place(_ cover: UIViewController) { covers.add(cover) }

    func lift(_ cover: UIViewController) {
        guard covers.contains(cover) else { return }
        covers.remove(cover)
        NotificationCenter.default.post(name: Self.didLift, object: nil)
    }

    func covers(_ window: UIWindow?) -> Bool {
        guard let window else { return false }
        return covers.allObjects.contains { $0.viewIfLoaded?.window === window }
    }
}

extension UIView {
    /// Whether it is in a window with nothing round it hidden or clear.
    var isDrawn: Bool {
        guard let window, !window.isHidden else { return false }
        var view: UIView? = self
        while let at = view, at !== window {
            if at.isHidden || at.alpha < 0.01 { return false }
            view = at.superview
        }
        return true
    }
}
