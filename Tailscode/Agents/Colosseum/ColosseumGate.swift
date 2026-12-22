import UIKit

/// The other way in: a finger that comes in from Home's trailing edge draws the globe out of it,
/// larger the further it is drawn, and lets it go to be the world or to go back.
@MainActor
final class ColosseumGate: NSObject, UIGestureRecognizerDelegate {
    private static let edge: CGFloat = 24
    /// How much of the screen's width the finger has to cross for the whole world.
    private static let reach: CGFloat = 0.8
    /// Let go of any larger than this, it opens.
    private static let opens = 0.25
    /// Let go of any faster than this, in opennesses a second, it goes where it was thrown.
    private static let thrown = 0.9

    private weak var home: HomeViewController?
    private weak var colosseum: ColosseumViewController?
    private let pan = UIPanGestureRecognizer()
    private var start = CGRect.zero

    init(home: HomeViewController) {
        self.home = home
        super.init()
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        pan.addTarget(self, action: #selector(drawn))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func install() { home?.view.addGestureRecognizer(pan) }

    @objc private func drawn() {
        guard let view = pan.view else { return }
        let across = Self.inward(view) / (view.bounds.width * Self.reach)
        let openness = Double(max(0, pan.translation(in: view).x * across)), speed = Double(pan.velocity(in: view).x * across)
        switch pan.state {
        case .began:
            guard let home else { return }
            colosseum = AgentsPresenter.draw(from: home, edge: start)
            colosseum?.draw(out: openness, of: start)
        case .changed:
            colosseum?.draw(out: openness, of: start)
        case .ended:
            colosseum?.letGo(leaving: openness < Self.opens ? speed < Self.thrown : speed < -Self.thrown, speed: speed)
        default:
            colosseum?.letGo(leaving: true, speed: 0)
        }
    }

    /// `1` where the trailing edge is the left one.
    private static func inward(_ view: UIView) -> CGFloat { view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 : -1 }

    /// The message box keeps its own sideways swipe, which walks its lanes, even at the edge.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let view = gesture.view, let home, isHomeAtRest, touch.view?.isDescendant(of: home.composerBar) != true else { return false }
        let point = touch.location(in: view)
        let fromEdge = Self.inward(view) > 0 ? point.x : view.bounds.width - point.x
        start = view.convert(CGRect(x: (Self.inward(view) > 0 ? 0 : view.bounds.width) - 14, y: point.y - 14, width: 28, height: 28), to: nil)
        return fromEdge <= Self.edge
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let view = pan.view else { return false }
        let speed = pan.velocity(in: view)
        return speed.x * Self.inward(view) > abs(speed.y)
    }

    /// Home alone in front: the root of a window that holds one stack, nothing over it or on its
    /// way, and the sidebar shut.
    private var isHomeAtRest: Bool {
        guard let home, let workspace = home.splitViewController as? WorkspaceSplitViewController, !workspace.isShowingColumns,
            workspace.presentedViewController == nil, let stack = home.navigationController, stack.viewControllers.first === home,
            stack.topViewController === home, stack.transitionCoordinator == nil, home.phoneSidebar?.sidebar.headsOpen != true,
            workspace.view.window?.windowScene?.activationState == .foregroundActive
        else { return false }
        return true
    }
}
