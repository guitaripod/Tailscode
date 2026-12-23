import UIKit

/// Where a picker waits for its press: at the root of the window it will open in, hidden.
///
/// A sheet laid out outside any window is laid out for nowhere. The type size, the theme, the
/// scale, the raised level of a sheet and the safe area all arrive with the window, and every word
/// and every cell is drawn again for them in the frame that first shows it. Here it is laid out
/// and drawn with what it will open with, at the size and the edge it will open at, so opening it
/// only moves it.
///
/// It never waits inside the screen that opens it. A screen that is pushed or popped is taken out of
/// the window or put back with everything in it, every view and constraint handed over before the
/// first frame of the move, and a party and a list of every model in Home's own view were what going
/// back from a chat waited for. The root of the window stays where it is.
@MainActor
final class PickerWings {
    /// A container that shows nobody anything, so what waits in it is never told it is appearing.
    private final class Container: UIViewController {
        override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isHidden = true
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
        }
    }

    private let container = Container()

    isolated deinit { leave() }

    /// Whether this is where a controller stands, as against on screen.
    static func hold(_ controller: UIViewController) -> Bool { controller.parent is Container }

    /// Stands a controller in the wings of the window its screen is in, laid out at the size it will
    /// have over that screen.
    func stand(_ controller: UIViewController, over presenter: UIViewController, size: CGSize) {
        guard let window = presenter.viewIfLoaded?.window, let root = window.rootViewController else { return }
        let isSheet = controller.modalPresentationStyle != .fullScreen
        join(root, isWide: window.traitCollection.horizontalSizeClass == .regular, asSheet: isSheet)
        let edge = root.view.bounds
        let hugsBottom = isSheet && window.traitCollection.horizontalSizeClass != .regular
        container.view.frame = CGRect(
            x: 0, y: hugsBottom ? edge.maxY - size.height : 0, width: size.width, height: size.height)
        if controller.parent !== container {
            Self.release(controller)
            container.addChild(controller)
            container.view.addSubview(controller.view)
            controller.didMove(toParent: container)
        }
        controller.view.frame = container.view.bounds
        controller.view.layoutIfNeeded()
    }

    /// Takes a controller out of the wings, for the screen to present.
    static func release(_ controller: UIViewController) {
        guard hold(controller) else { return }
        controller.willMove(toParent: nil)
        controller.view.removeFromSuperview()
        controller.removeFromParent()
    }

    private func join(_ root: UIViewController, isWide: Bool, asSheet: Bool) {
        container.traitOverrides.userInterfaceLevel = asSheet ? .elevated : .base
        container.traitOverrides.horizontalSizeClass = isWide && !asSheet ? .regular : .compact
        guard container.parent !== root else { return }
        leave()
        root.addChild(container)
        root.view.insertSubview(container.view, at: 0)
        container.didMove(toParent: root)
    }

    /// Takes the wings down with whatever still waits in them.
    private func leave() {
        guard container.parent != nil else { return }
        container.willMove(toParent: nil)
        container.view.removeFromSuperview()
        container.removeFromParent()
    }
}
