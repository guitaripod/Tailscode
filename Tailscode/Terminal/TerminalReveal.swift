import MidgarCore
import TailscodeCore
import UIKit

/// The way between a chat and its terminal: a finger in from the trailing screen edge (the right
/// edge in a left-to-right language) slides the terminal over the chat, which falls back out of
/// focus behind it, and a swipe the other way on the terminal, or its back button, slides it back
/// off. The motion and the feel are `DepthSlide`'s, the same the Agents board comes over Home with;
/// this is where it rides on the chat's navigation stack.
///
/// The navigation controller's delegate is borrowed only while the terminal this pushed is on top
/// or one of its transitions runs (`TerminalRevealRelay`), and handed back the moment any other
/// screen shows: a navigation delegate that offers custom transitions turns off the system's back
/// swipes, so it never stands in front of any other screen.
@MainActor
final class TerminalReveal: NSObject {
    private weak var chat: ChatViewController?
    private weak var terminal: TerminalViewController?
    private weak var borrowed: UINavigationController?
    private let relay = TerminalRevealRelay()
    private lazy var slide = DepthSlide(route: self)

    init(chat: ChatViewController) {
        self.chat = chat
        super.init()
        relay.reveal = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func install(in view: UIView) {
        slide.installEntry(on: view)
    }

    func uninstall() {
        guard !slide.isBusy else { return }
        slide.removeEntry()
        if chat?.navigationController?.topViewController !== terminal { handBack() }
    }

    /// The terminal this pushed has come on screen: its swipe back and its back button slide it
    /// off from here.
    func terminalAppeared(_ screen: TerminalViewController) {
        guard screen === terminal, TerminalRevealSetting.isEnabled,
            let navigation = screen.navigationController, navigation.topViewController === screen
        else { return }
        slide.pageAppeared(screen.view)
        borrow(navigation)
    }

    /// Opens the terminal the way the menu asks: the same slide, played by its spring alone.
    func open() {
        guard let chat, let navigation = chat.navigationController else { return }
        guard canReveal(in: navigation), slideCover(slide, byFinger: false) else {
            navigation.pushViewController(chat.terminalScreen(), animated: true)
            return
        }
    }

    private func canReveal(in navigation: UINavigationController) -> Bool {
        guard let chat else { return false }
        return TerminalRevealSetting.isEnabled && chat.offersTerminal
            && navigation.topViewController === chat
            && navigation.transitionCoordinator == nil
            && navigation.view.window != nil && chat.presentedViewController == nil
            && chat.view.window != nil && !slide.isBusy
    }

    private func canConceal(in navigation: UINavigationController) -> Bool {
        guard let chat, let terminal else { return false }
        let stack = navigation.viewControllers
        return TerminalRevealSetting.isEnabled
            && stack.last === terminal && stack.dropLast().last === chat
            && navigation.transitionCoordinator == nil
            && terminal.presentedViewController == nil && terminal.view.window != nil
            && !slide.isBusy
    }

    private func borrow(_ navigation: UINavigationController) {
        if let borrowed, borrowed !== navigation { handBack() }
        guard navigation.delegate !== relay else { return }
        relay.previous = navigation.delegate
        navigation.delegate = relay
        borrowed = navigation
    }

    private func handBack() {
        guard let navigation = borrowed else { return }
        borrowed = nil
        if navigation.delegate === relay { navigation.delegate = relay.previous }
        relay.previous = nil
    }

    fileprivate func navigationDidShow(_ screen: UIViewController) {
        guard !slide.isBusy, screen !== terminal else { return }
        handBack()
    }

    fileprivate func animationController(
        for operation: UINavigationController.Operation, from: UIViewController, to: UIViewController,
        in navigation: UINavigationController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        guard TerminalRevealSetting.isEnabled, let chat, let terminal else { return nil }
        if operation == .push, from === chat, to === terminal {
            return slide.animation(for: .cover)
        }
        if operation == .pop, from === terminal, to === chat, !Self.systemPopIsDriving(navigation) {
            return slide.animation(for: .uncover)
        }
        return nil
    }

    fileprivate func interactionController(
        for animationController: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        slide.interaction(for: animationController)
    }

    private static func systemPopIsDriving(_ navigation: UINavigationController) -> Bool {
        let driving: Set<UIGestureRecognizer.State> = [.began, .changed]
        return navigation.backSwipes.contains { driving.contains($0.state) }
    }

    #if DEBUG
        /// Drives the slide without a finger so a staged launch can photograph and check it.
        /// `progress` holds a paused interactive transition at that share; `open` or `cancel`
        /// carries it to an end.
        func stageReveal(at progress: CGFloat, ending: String? = nil) {
            slide.stage(.cover, at: progress, ending: ending)
        }

        /// The same for the way back from the terminal to the chat.
        func stageConceal(at progress: CGFloat, ending: String? = nil) {
            slide.stage(.uncover, at: progress, ending: ending)
        }
    #endif
}

extension TerminalReveal: DepthSlideRoute {
    var slideName: String { "terminal" }

    func slideMayCover(_ slide: DepthSlide) -> Bool {
        guard let navigation = chat?.navigationController else { return false }
        return canReveal(in: navigation)
    }

    /// A finger's slide passes the steering gate first; the menu has passed it already.
    func slideCover(_ slide: DepthSlide, byFinger: Bool) -> Bool {
        guard let chat, let navigation = chat.navigationController else { return false }
        if byFinger, !SteerGate.steer(from: chat, { [weak chat] in chat?.presentTerminal() }) { return false }
        let screen = chat.terminalScreen()
        terminal = screen
        borrow(navigation)
        navigation.pushViewController(screen, animated: true)
        return true
    }

    func slideMayUncover(_ slide: DepthSlide) -> Bool {
        guard let navigation = terminal?.navigationController else { return false }
        return canConceal(in: navigation)
    }

    func slideUncover(_ slide: DepthSlide) {
        guard let navigation = terminal?.navigationController else { return }
        terminal?.view.endEditing(true)
        borrow(navigation)
        navigation.popViewController(animated: true)
    }

    func slideGround(_ slide: DepthSlide) -> UIView? { chat?.view }

    func slidePageColor(_ slide: DepthSlide) -> UIColor {
        terminal?.view.backgroundColor ?? .black
    }

    func slide(_ slide: DepthSlide, willShow page: UIViewController) {
        (page as? TerminalViewController)?.showFirstFrame()
    }

    /// Kept while the terminal stands on top; handed back as soon as the chat or anything else does.
    func slide(_ slide: DepthSlide, restedOnPage onPage: Bool) {
        if onPage, let terminal {
            terminalAppeared(terminal)
            return
        }
        handBack()
        if let terminal, terminal.navigationController == nil { self.terminal = nil }
        chat?.applyBarItems()
    }

    func slide(_ slide: DepthSlide, outranks other: UIGestureRecognizer) -> Bool {
        terminal?.navigationController?.backSwipes.contains { $0 === other } ?? false
    }
}

/// Stands in as a navigation controller's delegate while a `TerminalReveal` needs it, passing
/// everything it does not answer itself to the delegate it replaced.
@MainActor
final class TerminalRevealRelay: NSObject, UINavigationControllerDelegate {
    weak var reveal: TerminalReveal?
    nonisolated(unsafe) weak var previous: (any UINavigationControllerDelegate)?

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || (previous?.responds(to: selector) ?? false)
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        previous?.responds(to: selector) == true ? previous : nil
    }

    func navigationController(
        _ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool
    ) {
        previous?.navigationController?(navigationController, willShow: viewController, animated: animated)
    }

    func navigationController(
        _ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool
    ) {
        let previous = previous
        reveal?.navigationDidShow(viewController)
        previous?.navigationController?(navigationController, didShow: viewController, animated: animated)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from fromVC: UIViewController, to toVC: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        if let own = reveal?.animationController(for: operation, from: fromVC, to: toVC, in: navigationController) {
            return own
        }
        return previous?.navigationController?(
            navigationController, animationControllerFor: operation, from: fromVC, to: toVC)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        if let own = reveal?.interactionController(for: animationController) {
            return own
        }
        return previous?.navigationController?(navigationController, interactionControllerFor: animationController)
    }
}
