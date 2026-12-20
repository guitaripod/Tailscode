import CoreImage
import MidgarCore
import TailscodeCore
import UIKit

/// The reveal between a chat and its terminal. A finger in from the trailing screen edge (the
/// right edge in a left-to-right language) blurs the chat and dissolves it away like an iPhone Duo
/// unfolding, uncovering the shell underneath; a swipe the other way on the terminal, or its back
/// button, plays the same picture in reverse and the chat sharpens back into place. Each drag
/// drives a paused property animator, so it can be reversed before it lands.
///
/// The navigation controller's delegate is borrowed only while the terminal this reveal pushed is
/// on top or one of its transitions runs (`TerminalRevealRelay`), and handed back the moment any
/// other screen shows: a navigation delegate that offers custom transitions turns off the system's
/// back swipes, so it never stands in front of any other screen.
@MainActor
final class TerminalReveal: NSObject {
    private enum Way { case reveal, conceal }

    private weak var chat: ChatViewController?
    private weak var terminal: TerminalViewController?
    private weak var borrowed: UINavigationController?
    private let entryPan = UIPanGestureRecognizer()
    private let exitPan = UIPanGestureRecognizer()
    private let relay = TerminalRevealRelay()
    private var motion = TerminalRevealMotion(width: 390)
    private var way = Way.reveal
    private var scrollWasEnabled: Bool?
    private var edgeStart: CGPoint?

    private var drivesInteractively = false
    private var isDragging = false
    private var isEnding = false
    private var crossedCommit = false
    private var progress: CGFloat = 0
    private var pendingProgress: CGFloat?
    private var pendingRelease: (velocity: CGFloat, forcedCancel: Bool)?
    private var transitionContext: (any UIViewControllerContextTransitioning)?
    private var animator: UIViewPropertyAnimator?
    private var settledFinished: Bool?
    private var didSetup = false
    private var overlays: [UIView] = []
    private var touched: [UIView] = []
    private var chatPicture: UIImage?
    private var chatBlur: UIImage?

    private static let duration: TimeInterval = 0.5
    private static let blurRadius: CGFloat = 18
    private static let lift: CGFloat = 1.06
    private static let edgeWidth: CGFloat = 24
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    init(chat: ChatViewController) {
        self.chat = chat
        super.init()
        relay.reveal = self
        for pan in [entryPan, exitPan] {
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.addTarget(self, action: #selector(handlePan(_:)))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func install(in view: UIView) {
        guard entryPan.view !== view else { return }
        entryPan.view?.removeGestureRecognizer(entryPan)
        view.addGestureRecognizer(entryPan)
    }

    func uninstall() {
        guard !isBusy else { return }
        entryPan.view?.removeGestureRecognizer(entryPan)
        if chat?.navigationController?.topViewController !== terminal { handBack() }
    }

    private var isBusy: Bool { isDragging || isEnding || transitionContext != nil }

    /// The terminal this reveal pushed has come on screen: its swipe back and its back button
    /// play the reveal in reverse from here.
    func terminalAppeared(_ screen: TerminalViewController) {
        guard screen === terminal, TerminalRevealSetting.isEnabled,
            let navigation = screen.navigationController, navigation.topViewController === screen
        else { return }
        if exitPan.view !== screen.view {
            exitPan.view?.removeGestureRecognizer(exitPan)
            screen.view.addGestureRecognizer(exitPan)
        }
        borrow(navigation)
    }

    /// Opens the terminal the way the menu asks: the same reveal, played by its animator alone.
    func open() {
        guard let chat, let navigation = chat.navigationController else { return }
        guard canReveal(in: navigation) else {
            navigation.pushViewController(chat.terminalScreen(), animated: true)
            return
        }
        reveal(in: navigation, interactive: false)
    }

    private func reveal(in navigation: UINavigationController, interactive: Bool) {
        guard let chat else { return }
        let screen = chat.terminalScreen()
        terminal = screen
        if UIAccessibility.isReduceMotionEnabled {
            chatPicture = nil
            chatBlur = nil
        } else {
            chatPicture = Self.photograph(chat.view)
            chatBlur = chatPicture.flatMap { Self.blurred($0, radius: Self.blurRadius) }
        }
        way = .reveal
        motion = TerminalRevealMotion(width: Double(chat.view.bounds.width))
        begin(interactive: interactive)
        if interactive {
            scrollWasEnabled = chat.collectionView.isScrollEnabled
            chat.collectionView.isScrollEnabled = false
        }
        borrow(navigation)
        navigation.pushViewController(screen, animated: true)
    }

    private func conceal(in navigation: UINavigationController) {
        terminal?.view.endEditing(true)
        motion = TerminalRevealMotion(width: Double(navigation.view.bounds.width))
        way = .conceal
        begin(interactive: true)
        borrow(navigation)
        navigation.popViewController(animated: true)
    }

    private func begin(interactive: Bool) {
        drivesInteractively = interactive
        isDragging = interactive
        isEnding = false
        progress = 0
        pendingProgress = nil
        pendingRelease = nil
        crossedCommit = false
        if interactive { Theme.Haptics.selection() }
    }

    private func canReveal(in navigation: UINavigationController) -> Bool {
        guard let chat else { return false }
        return TerminalRevealSetting.isEnabled && chat.offersTerminal
            && navigation.topViewController === chat
            && navigation.transitionCoordinator == nil
            && navigation.view.window != nil && chat.presentedViewController == nil
            && chat.view.window != nil && !isBusy
    }

    private func canConceal(in navigation: UINavigationController) -> Bool {
        guard let chat, let terminal else { return false }
        let stack = navigation.viewControllers
        return TerminalRevealSetting.isEnabled
            && stack.last === terminal && stack.dropLast().last === chat
            && navigation.transitionCoordinator == nil
            && terminal.presentedViewController == nil && terminal.view.window != nil
            && !isBusy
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
        guard !isBusy, screen !== terminal else { return }
        handBack()
    }

    fileprivate func animationController(
        for operation: UINavigationController.Operation, from: UIViewController, to: UIViewController,
        in navigation: UINavigationController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        guard TerminalRevealSetting.isEnabled, let chat, let terminal else { return nil }
        if operation == .push, from === chat, to === terminal, way == .reveal {
            return self
        }
        if operation == .pop, from === terminal, to === chat, !Self.systemPopIsDriving(navigation) {
            if !isDragging {
                way = .conceal
                drivesInteractively = false
            }
            return self
        }
        return nil
    }

    fileprivate func interactionController(
        for animationController: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        guard animationController === self, drivesInteractively else { return nil }
        return self
    }

    private static func systemPopIsDriving(_ navigation: UINavigationController) -> Bool {
        let driving: Set<UIGestureRecognizer.State> = [.began, .changed]
        return navigation.backSwipes.contains { driving.contains($0.state) }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let host = gesture.view else { return }
        let towardOpen = gesture === entryPan ? Self.trailingToLeading(for: host) : -Self.trailingToLeading(for: host)
        let distance = gesture.translation(in: host).x * towardOpen
        let velocity = gesture.velocity(in: host).x * towardOpen
        switch gesture.state {
        case .began:
            guard startDrag(with: gesture) else { return }
            update(distance: distance)
        case .changed:
            guard isDragging else { return }
            update(distance: distance)
        case .ended:
            guard isDragging else { return }
            end(velocity: velocity, forcedCancel: false)
        case .cancelled, .failed:
            guard isDragging else { return }
            end(velocity: 0, forcedCancel: true)
        default:
            break
        }
    }

    private func startDrag(with gesture: UIPanGestureRecognizer) -> Bool {
        if gesture === entryPan {
            guard let chat, let navigation = chat.navigationController, canReveal(in: navigation),
                SteerGate.steer(from: chat, { [weak chat] in chat?.presentTerminal() })
            else { return false }
            reveal(in: navigation, interactive: true)
            return true
        }
        guard let navigation = terminal?.navigationController, canConceal(in: navigation) else { return false }
        conceal(in: navigation)
        return true
    }

    private func update(distance: CGFloat) {
        let next = CGFloat(motion.progress(translation: Double(distance)))
        if !crossedCommit, next >= CGFloat(TerminalRevealMotion.commitShare) {
            crossedCommit = true
            Theme.Haptics.selection()
        } else if next < CGFloat(TerminalRevealMotion.commitShare) * 0.6 {
            crossedCommit = false
        }
        apply(progress: next)
    }

    private func apply(progress next: CGFloat) {
        progress = next
        guard let context = transitionContext, let animator else {
            pendingProgress = next
            return
        }
        animator.fractionComplete = next
        context.updateInteractiveTransition(next)
    }

    private func end(velocity: CGFloat, forcedCancel: Bool) {
        guard let context = transitionContext, let animator else {
            pendingRelease = (velocity, forcedCancel)
            return
        }
        isDragging = false
        isEnding = true
        let finish = !forcedCancel && motion.opens(progress: Double(progress), velocity: Double(velocity))
        settledFinished = finish
        if finish {
            context.finishInteractiveTransition()
        } else {
            context.cancelInteractiveTransition()
        }
        animator.pauseAnimation()
        animator.isReversed = !finish
        let remaining = finish ? 1 - progress : progress
        let thrown = abs(velocity) / (CGFloat(max(motion.travel, 1)) * max(remaining, 0.05))
        let speed = CGVector(dx: min(thrown, 8), dy: 0)
        let timing = UISpringTimingParameters(dampingRatio: 1, initialVelocity: speed)
        animator.continueAnimation(withTimingParameters: timing, durationFactor: max(0.4, remaining))
    }


    private func compose(_ context: any UIViewControllerContextTransitioning) {
        guard !didSetup else { return }
        didSetup = true
        transitionContext = context
        let container = context.containerView
        guard let toVC = context.viewController(forKey: .to),
            let toView = context.view(forKey: .to) ?? toVC.viewIfLoaded
        else { return }
        let frame = context.finalFrame(for: toVC)
        toView.frame = frame.isEmpty ? container.bounds : frame
        container.addSubview(toView)
        toView.layoutIfNeeded()
        switch way {
        case .reveal:
            (toVC as? TerminalViewController)?.showFirstFrame()
            composeReveal(in: container, terminalView: toView)
        case .conceal:
            composeConceal(chatView: toView, in: container)
        }
    }

    /// The chat's photograph lies over the terminal; it blurs within the first half and fades
    /// while it grows, so the shell surfaces through a dissolving chat.
    private func composeReveal(in container: UIView, terminalView: UIView) {
        guard let chatPicture else {
            terminalView.alpha = 0
            touched.append(terminalView)
            return
        }
        overlays.append(Self.picture(sharp: chatPicture, blur: chatBlur, in: container))
    }

    /// The same photograph, taken of the chat as it stands now, starts where the reveal ended,
    /// faded out, grown and blurred, and is carried back along the reveal's own frames in reverse;
    /// the live chat takes its place only once it has landed, so the way back is the way in
    /// played backwards and nothing in the chat moves while it comes.
    private func composeConceal(chatView: UIView, in container: UIView) {
        let photo = UIAccessibility.isReduceMotionEnabled ? nil : Self.photograph(chatView, fromScreen: false)
        chatView.alpha = 0
        touched.append(chatView)
        guard let photo else { return }
        let blur = Self.blurred(photo, radius: Self.blurRadius) ?? chatBlur
        let picture = Self.picture(sharp: photo, blur: blur, in: container)
        picture.alpha = 0
        picture.transform = CGAffineTransform(scaleX: Self.lift, y: Self.lift)
        picture.viewWithTag(Self.blurTag)?.alpha = 1
        overlays.append(picture)
    }

    private static func picture(sharp: UIImage, blur: UIImage?, in container: UIView) -> UIView {
        let picture = UIView(frame: container.bounds)
        picture.isUserInteractionEnabled = false
        let photo = UIImageView(image: sharp)
        photo.frame = picture.bounds
        photo.contentMode = .scaleToFill
        picture.addSubview(photo)
        if let blur {
            let blurred = UIImageView(image: blur)
            blurred.frame = picture.bounds
            blurred.contentMode = .scaleToFill
            blurred.alpha = 0
            blurred.tag = blurTag
            picture.addSubview(blurred)
        }
        container.addSubview(picture)
        return picture
    }

    private static let blurTag = 0x7E7

    private func keyframes() {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let lifted = CGAffineTransform(scaleX: Self.lift, y: Self.lift)
        switch way {
        case .reveal:
            guard let picture = overlays.first else {
                let terminalView = touched.first
                UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
                    UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) { terminalView?.alpha = 1 }
                }
                return
            }
            let blur = picture.viewWithTag(Self.blurTag)
            UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
                UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.45) { blur?.alpha = 1 }
                UIView.addKeyframe(withRelativeStartTime: 0.2, relativeDuration: 0.8) { picture.alpha = 0 }
                if !reduceMotion {
                    UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) { picture.transform = lifted }
                }
            }
        case .conceal:
            guard let picture = overlays.first else {
                let chatView = touched.first
                UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
                    UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) { chatView?.alpha = 1 }
                }
                return
            }
            let blur = picture.viewWithTag(Self.blurTag)
            UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
                UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.8) { picture.alpha = 1 }
                UIView.addKeyframe(withRelativeStartTime: 0.55, relativeDuration: 0.45) { blur?.alpha = 0 }
                UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) { picture.transform = .identity }
            }
        }
    }

    private func completeWithoutAnimation(_ context: any UIViewControllerContextTransitioning) {
        let finished = !context.transitionWasCancelled
        context.completeTransition(finished)
        settle(finished: finished)
    }

    private func animationCompleted() {
        guard let context = transitionContext else { return }
        let finished = settledFinished ?? !context.transitionWasCancelled
        let reached = progress
        context.completeTransition(finished)
        MidgarLog.info(
            "terminal \(way == .reveal ? "reveal" : "conceal") \(finished ? "finished" : "cancelled") progress=\(String(format: "%.2f", reached))",
            category: .ui)
        settle(finished: finished)
    }

    /// Clears the transition away and decides whether the delegate is still needed: kept while the
    /// terminal stands on top, handed back as soon as the chat or anything else does.
    private func settle(finished: Bool) {
        let landedOnTerminal = (way == .reveal) == finished
        let wasReveal = way == .reveal
        for view in overlays { view.removeFromSuperview() }
        overlays = []
        for view in touched {
            view.alpha = 1
            view.transform = .identity
        }
        touched = []
        animator = nil
        transitionContext = nil
        if let scrollWasEnabled {
            chat?.collectionView.isScrollEnabled = scrollWasEnabled
            self.scrollWasEnabled = nil
        }
        pendingProgress = nil
        pendingRelease = nil
        didSetup = false
        isDragging = false
        isEnding = false
        settledFinished = nil
        drivesInteractively = false
        progress = 0
        way = .reveal
        chatPicture = nil
        if landedOnTerminal {
            if let terminal { terminalAppeared(terminal) }
        } else {
            handBack()
            if wasReveal { terminal = nil }
            chat?.applyBarItems()
        }
    }

    /// A picture of `view`: taken from the screen when it is the chat on show for the reveal, or
    /// drawn from `view`'s own layers when it is the chat waiting under the terminal for the way
    /// back, whose on-screen pixels the terminal covers and a fresh screen capture comes back blank.
    private static func photograph(_ view: UIView, fromScreen: Bool = true) -> UIImage? {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = max(1, view.traitCollection.displayScale)
        format.opaque = false
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            if fromScreen {
                view.drawHierarchy(in: bounds, afterScreenUpdates: false)
            } else {
                AuroraInkView.lendingWords(under: view) { view.layer.render(in: context.cgContext) }
            }
        }
    }

    private static func blurred(_ image: UIImage, radius: CGFloat) -> UIImage? {
        guard let source = image.cgImage else { return nil }
        let factor: CGFloat = 0.25
        let input = CIImage(cgImage: source).transformed(
            by: CGAffineTransform(scaleX: factor, y: factor))
        let extent = input.extent.integral
        guard extent.width >= 1, extent.height >= 1,
            let filter = CIFilter(name: "CIGaussianBlur")
        else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(radius * image.scale * factor, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: extent),
            let rendered = ciContext.createCGImage(output, from: extent)
        else { return nil }
        return UIImage(cgImage: rendered)
    }

    /// +1 when a finger moving right travels from the trailing edge toward the leading one.
    private static func trailingToLeading(for view: UIView) -> CGFloat {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 : -1
    }

    private static func isTrailingEdge(_ point: CGPoint, in view: UIView) -> Bool {
        if view.effectiveUserInterfaceLayoutDirection == .rightToLeft {
            return point.x <= edgeWidth
        }
        return point.x >= view.bounds.width - edgeWidth
    }

    #if DEBUG
        /// Drives the reveal without a finger so a staged launch can photograph and check it.
        /// `progress` holds a paused interactive transition at that share; `open` or `cancel`
        /// carries it to an end.
        func stageReveal(at progress: CGFloat, ending: String? = nil) {
            guard let navigation = chat?.navigationController, canReveal(in: navigation) else { return }
            reveal(in: navigation, interactive: true)
            stageEnd(at: progress, ending: ending)
        }

        /// The same for the way back from the terminal to the chat.
        func stageConceal(at progress: CGFloat, ending: String? = nil) {
            guard let navigation = terminal?.navigationController, canConceal(in: navigation) else { return }
            conceal(in: navigation)
            stageEnd(at: progress, ending: ending)
        }

        private func stageEnd(at share: CGFloat, ending: String?) {
            apply(progress: min(max(share, 0), 1))
            guard let ending else { return }
            if ending == "open" {
                end(velocity: CGFloat(TerminalRevealMotion.flick), forcedCancel: false)
            } else if ending == "cancel" {
                end(velocity: -CGFloat(TerminalRevealMotion.flick), forcedCancel: false)
            } else {
                end(velocity: 0, forcedCancel: true)
            }
        }
    #endif
}

extension TerminalReveal: UIViewControllerAnimatedTransitioning, UIViewControllerInteractiveTransitioning {
    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        Self.duration
    }

    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        guard !transitionContext.isInteractive else { return }
        compose(transitionContext)
        guard let property = interruptibleAnimator(using: transitionContext) as? UIViewPropertyAnimator else {
            completeWithoutAnimation(transitionContext)
            return
        }
        property.startAnimation()
    }

    func interruptibleAnimator(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> any UIViewImplicitlyAnimating {
        if let animator { return animator }
        compose(transitionContext)
        let timing: UITimingCurveProvider =
            transitionContext.isInteractive
            ? UICubicTimingParameters(animationCurve: .linear)
            : UICubicTimingParameters(
                controlPoint1: CGPoint(x: 0.22, y: 0.8), controlPoint2: CGPoint(x: 0.24, y: 1))
        let property = UIViewPropertyAnimator(duration: Self.duration, timingParameters: timing)
        property.scrubsLinearly = true
        property.addAnimations { [weak self] in self?.keyframes() }
        property.addCompletion { [weak self] _ in self?.animationCompleted() }
        animator = property
        return property
    }

    func startInteractiveTransition(_ transitionContext: any UIViewControllerContextTransitioning) {
        self.transitionContext = transitionContext
        guard let property = interruptibleAnimator(using: transitionContext) as? UIViewPropertyAnimator else {
            transitionContext.cancelInteractiveTransition()
            transitionContext.completeTransition(false)
            settle(finished: false)
            return
        }
        property.pauseAnimation()
        if let pendingProgress {
            self.pendingProgress = nil
            property.fractionComplete = pendingProgress
            transitionContext.updateInteractiveTransition(pendingProgress)
        }
        if let release = pendingRelease {
            pendingRelease = nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isDragging else { return }
                self.end(velocity: release.velocity, forcedCancel: release.forcedCancel)
            }
        }
    }
}

extension TerminalReveal: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === entryPan && other === chat?.collectionView.panGestureRecognizer
    }

    /// On the terminal the swipe back is this reveal's: the system's two back swipes, and the
    /// terminal's own scrolling drag, wait until a sideways drag has been ruled out.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === exitPan, let surface = exitPan.view else { return false }
        if let navigation = terminal?.navigationController,
            navigation.backSwipes.contains(where: { $0 === other })
        {
            return true
        }
        return other is UIPanGestureRecognizer && other.view?.isDescendant(of: surface) == true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard TerminalRevealSetting.isEnabled, let host = gestureRecognizer.view else { return false }
        guard gestureRecognizer === entryPan else { return gestureRecognizer === exitPan }
        let point = touch.location(in: host)
        guard Self.isTrailingEdge(point, in: host) else { return false }
        edgeStart = point
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let host = pan.view else { return false }
        let velocity = Self.heading(of: pan, in: host)
        guard abs(velocity.x) > abs(velocity.y) * 1.2 else { return false }
        let toward = Self.trailingToLeading(for: host)
        if pan === entryPan {
            guard let chat, let navigation = chat.navigationController, canReveal(in: navigation),
                let start = edgeStart, Self.isTrailingEdge(start, in: host)
            else { return false }
            return velocity.x * toward > 0
        }
        guard pan === exitPan, let navigation = terminal?.navigationController, canConceal(in: navigation)
        else { return false }
        return velocity.x * toward < 0
    }

    /// Which way a drag is going as it begins: the distance it has come, which a slow, deliberate
    /// drag has even when its speed reads as nothing, or its speed when it has not moved yet.
    private static func heading(of pan: UIPanGestureRecognizer, in view: UIView) -> CGPoint {
        let moved = pan.translation(in: view)
        return moved == .zero ? pan.velocity(in: view) : moved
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
