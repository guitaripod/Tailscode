import TailscodeCore
import UIKit

/// The way between a screen and the Studio: a finger in from the trailing screen edge (the right
/// edge in a left-to-right language) slides the Studio over the screen, which falls back out of
/// focus behind it, and a swipe the other way on the Studio, or its close button, slides it
/// back off. The motion and the feel are `DepthSlide`'s; this is where it rides on a
/// presentation, the Studio's own `StudioNavigationController` standing over the screen instead
/// of a push on its navigation stack, so Done and the swipe both go back to what was there
/// exactly as it stood. A chat and Home both come in through here; `atRest` says when the edge
/// is the Studio's on a screen that is alone in front, with nothing over it.
///
/// The Studio is a place the person opens freely, so unlike the terminal there is no gate and
/// no setting: the edge is always the Studio's.
@MainActor
final class StudioReveal: NSObject {
    private weak var presenter: UIViewController?
    private weak var studio: StudioNavigationController?
    private let atRest: @MainActor () -> Bool
    private lazy var slide = DepthSlide(route: self)

    init(presenter: UIViewController, atRest: @escaping @MainActor () -> Bool) {
        self.presenter = presenter
        self.atRest = atRest
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func install(in view: UIView) {
        slide.installEntry(on: view)
    }

    func uninstall() {
        guard !slide.isBusy else { return }
        slide.removeEntry()
    }

    /// The Studio this presented has come on screen: its swipe back slides it off from here.
    private func studioAppeared(_ screen: StudioNavigationController) {
        guard screen === studio, screen.presentingViewController === presenter,
            screen.presentedViewController == nil, screen.view.window != nil
        else { return }
        slide.pageAppeared(screen.view)
    }

    private func canCover() -> Bool {
        guard let presenter, atRest(), presenter.view.window != nil,
            presenter.presentedViewController == nil,
            StudioNavigationController.standing(in: presenter) == nil, !slide.isBusy
        else { return false }
        return true
    }

    private func canUncover() -> Bool {
        guard let studio, studio.presentingViewController === presenter,
            studio.presentedViewController == nil, !studio.isBeingDismissed,
            studio.view.window != nil, !slide.isBusy
        else { return false }
        return true
    }

    #if DEBUG
        /// Drives the slide without a finger so a staged launch can photograph and check it.
        /// `progress` holds a paused interactive transition at that share; `open` or `cancel`
        /// carries it to an end.
        func stageOpen(at progress: CGFloat, ending: String? = nil) {
            slide.stage(.cover, at: progress, ending: ending)
        }

        /// The same for the way back from the Studio to the screen under it.
        func stageClose(at progress: CGFloat, ending: String? = nil) {
            slide.stage(.uncover, at: progress, ending: ending)
        }
    #endif
}

extension StudioReveal: DepthSlideRoute {
    var slideName: String { "studio" }

    func slideMayCover(_ slide: DepthSlide) -> Bool { canCover() }

    func slideCover(_ slide: DepthSlide, byFinger: Bool) -> Bool {
        guard let presenter, canCover() else { return false }
        let screen = StudioNavigationController(lane: StudioDoorLight.now.lane)
        screen.transitioningDelegate = self
        studio = screen
        presenter.present(screen, animated: true)
        return true
    }

    func slideMayUncover(_ slide: DepthSlide) -> Bool { canUncover() }

    func slideUncover(_ slide: DepthSlide) {
        studio?.dismiss(animated: true)
    }

    func slideGround(_ slide: DepthSlide) -> UIView? { presenter?.view }

    func slidePageColor(_ slide: DepthSlide) -> UIColor {
        studio?.view.backgroundColor ?? .black
    }

    func slide(_ slide: DepthSlide, restedOnPage onPage: Bool) {
        if onPage {
            if let studio { studioAppeared(studio) }
            return
        }
        if studio?.presentingViewController == nil { self.studio = nil }
    }
}

extension StudioReveal: UIViewControllerTransitioningDelegate {
    func presentationController(
        forPresented presented: UIViewController, presenting: UIViewController,
        sourceViewController: UIViewController
    ) -> UIPresentationController? { nil }

    func animationController(
        forPresented presented: UIViewController, presenting presentingViewController: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        guard presented === studio else { return nil }
        return slide.animation(for: .cover)
    }

    func animationController(forDismissed dismissed: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        guard dismissed === studio else { return nil }
        return slide.animation(for: .uncover)
    }

    func interactionControllerForPresentation(
        using animator: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        slide.interaction(for: animator)
    }

    func interactionControllerForDismissal(
        using animator: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        slide.interaction(for: animator)
    }
}
