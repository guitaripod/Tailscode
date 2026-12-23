import UIKit

/// Where a picker waits for its press: in its screen's own hierarchy, hidden.
///
/// A sheet laid out outside any window is laid out for nowhere. The type size, the theme, the
/// scale, the raised level of a sheet and the safe area all arrive with the window, and every word
/// and every cell is drawn again for them in the frame that first shows it. Here it is laid out
/// and drawn with what it will open with, at the size and the edge it will open at, so opening it
/// only moves it.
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

    /// Whether this is where a controller stands, as against on screen.
    static func hold(_ controller: UIViewController) -> Bool { controller.parent is Container }

    /// Stands a controller in the wings of the screen it will open over, laid out at the size it
    /// will have there.
    func stand(_ controller: UIViewController, over presenter: UIViewController, size: CGSize) {
        join(presenter, asSheet: controller.modalPresentationStyle != .fullScreen)
        let edge = presenter.view.bounds
        let isSheet = controller.modalPresentationStyle != .fullScreen
        let hugsBottom = isSheet && presenter.view.window?.traitCollection.horizontalSizeClass != .regular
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

    private func join(_ presenter: UIViewController, asSheet: Bool) {
        let isWide = presenter.view.window?.traitCollection.horizontalSizeClass == .regular
        container.traitOverrides.userInterfaceLevel = asSheet ? .elevated : .base
        container.traitOverrides.horizontalSizeClass = isWide && !asSheet ? .regular : .compact
        guard container.parent !== presenter else { return }
        if container.parent != nil {
            container.willMove(toParent: nil)
            container.view.removeFromSuperview()
            container.removeFromParent()
        }
        presenter.addChild(container)
        presenter.view.insertSubview(container.view, at: 0)
        container.didMove(toParent: presenter)
    }
}
