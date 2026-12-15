import CoreImage
import MidgarCore
import TailscodeCore
import UIKit

/// The reveal from a chat to its terminal: a finger drags left (right in a right-to-left language)
/// and the chat blurs and dissolves away like an iPhone Duo unfolding, uncovering the shell
/// underneath. The drag drives a paused property animator, so it can be reversed before it lands,
/// and the same animator plays the transition by itself when the menu opens the terminal.
@MainActor
final class TerminalReveal: NSObject, UIViewControllerAnimatedTransitioning, UIViewControllerInteractiveTransitioning {
    private weak var chat: ChatViewController?
    private let pan = UIPanGestureRecognizer()
    private var touched: UIView?
    private var motion = TerminalRevealMotion(width: 390)

    private(set) var pendingTerminal: TerminalViewController?
    private(set) var wantsInteractiveStart = false

    private var isDragging = false
    private var progress: CGFloat = 0
    private var pendingProgress: CGFloat?
    private var pendingRelease: (velocity: CGFloat, forcedCancel: Bool)?
    private var transitionContext: (any UIViewControllerContextTransitioning)?
    private var animator: UIViewPropertyAnimator?
    private var picture: UIView?
    private var blurredView: UIImageView?
    private var barMask: UIView?
    private var presetSnapshot: UIImage?
    private var didSetup = false
    private var isEnding = false
    private var crossedCommit = false
    private var settledOpen: Bool?

    private static let duration: TimeInterval = 0.46
    private static let blurRadius: CGFloat = 14
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    init(chat: ChatViewController) {
        self.chat = chat
        super.init()
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        pan.addTarget(self, action: #selector(handlePan(_:)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Listens for the swipe on the chat's own view; the transcript's vertical scroll waits for it
    /// to fail so a sideways pull is never eaten by the list.
    func install(in view: UIView) {
        guard pan.view == nil else { return }
        view.addGestureRecognizer(pan)
        guard let chat else { return }
        chat.collectionView.panGestureRecognizer.require(toFail: pan)
    }

    /// Opens the terminal the way the menu asks: the same reveal, played by its animator alone.
    func open() {
        guard let chat, let navigation = chat.navigationController, canStart(in: navigation) else {
            return
        }
        let terminal = chat.terminalScreen()
        wantsInteractiveStart = false
        guard navigation.delegate is WorkspaceSplitViewController else {
            navigation.pushViewController(terminal, animated: true)
            return
        }
        if !UIAccessibility.isReduceMotionEnabled {
            presetSnapshot = Self.photograph(navigation.view)
        }
        pendingTerminal = terminal
        navigation.pushViewController(terminal, animated: true)
    }

    private var canReveal: Bool {
        guard let chat, let navigation = chat.navigationController else { return false }
        return canStart(in: navigation)
    }

    private func canStart(in navigation: UINavigationController) -> Bool {
        guard let chat else { return false }
        return chat.offersTerminal && navigation.topViewController === chat
            && navigation.delegate is WorkspaceSplitViewController
            && navigation.transitionCoordinator == nil
            && navigation.view.window != nil && chat.presentedViewController == nil
            && chat.view.window != nil && pendingTerminal == nil && !isDragging
            && !isEnding
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let chat, let host = chat.view else { return }
        let forward = Self.fingerForward(for: host)
        let distance = gesture.translation(in: host).x * forward
        let velocity = gesture.velocity(in: host).x * forward
        switch gesture.state {
        case .began:
            guard beginInteractive() else { return }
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

    private func beginInteractive() -> Bool {
        guard let chat, let navigation = chat.navigationController, canStart(in: navigation) else {
            return false
        }
        guard SteerGate.steer(from: chat, { [weak chat] in chat?.presentTerminal() }) else {
            return false
        }
        let terminal = chat.terminalScreen()
        motion = TerminalRevealMotion(width: Double(chat.view.bounds.width))
        presetSnapshot = Self.photograph(navigation.view)
        wantsInteractiveStart = true
        pendingTerminal = terminal
        isDragging = true
        isEnding = false
        progress = 0
        pendingProgress = nil
        pendingRelease = nil
        crossedCommit = false
        Theme.Haptics.selection()
        navigation.pushViewController(terminal, animated: true)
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
        let open = !forcedCancel && motion.opens(progress: Double(progress), velocity: Double(velocity))
        settledOpen = open
        if open {
            context.finishInteractiveTransition()
        } else {
            context.cancelInteractiveTransition()
        }
        animator.pauseAnimation()
        animator.isReversed = !open
        let remaining = open ? 1 - progress : progress
        let factor = max(0.35, remaining)
        animator.continueAnimation(
            withTimingParameters: UICubicTimingParameters(animationCurve: .easeOut),
            durationFactor: factor)
    }

    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        Self.duration
    }

    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        guard !transitionContext.isInteractive else { return }
        prepareIfNeeded(transitionContext)
        if UIAccessibility.isReduceMotionEnabled || picture == nil {
            completeWithoutAnimation(transitionContext)
            return
        }
        guard let property = interruptibleAnimator(using: transitionContext) as? UIViewPropertyAnimator else {
            completeWithoutAnimation(transitionContext)
            return
        }
        property.startAnimation()
    }

    func interruptibleAnimator(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> any UIViewImplicitlyAnimating {
        if let animator, let property = animator as? UIViewPropertyAnimator { return property }
        prepareIfNeeded(transitionContext)
        let interactive = transitionContext.isInteractive
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let timing: UITimingCurveProvider =
            interactive
            ? UICubicTimingParameters(animationCurve: .linear)
            : UICubicTimingParameters(animationCurve: .easeOut)
        let property = UIViewPropertyAnimator(duration: Self.duration, timingParameters: timing)
        property.scrubsLinearly = true
        property.addAnimations { [weak self] in
            guard let self else { return }
            if reduceMotion {
                self.blurredView?.alpha = 0
            } else {
                self.blurredView?.alpha = 1
                self.picture?.transform = CGAffineTransform(scaleX: 1.035, y: 1.035)
            }
            self.picture?.alpha = 0
        }
        property.addCompletion { [weak self] _ in
            self?.animationCompleted()
        }
        animator = property
        return property
    }

    func startInteractiveTransition(_ transitionContext: any UIViewControllerContextTransitioning) {
        self.transitionContext = transitionContext
        prepareIfNeeded(transitionContext)
        guard let property = interruptibleAnimator(using: transitionContext) as? UIViewPropertyAnimator else {
            cancelWithoutAnimation(transitionContext)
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

    private func prepareIfNeeded(_ context: any UIViewControllerContextTransitioning) {
        guard !didSetup else { return }
        didSetup = true
        transitionContext = context
        let container = context.containerView
        guard let toVC = context.viewController(forKey: .to) as? TerminalViewController,
            let fromVC = context.viewController(forKey: .from),
            let toView = context.view(forKey: .to) ?? toVC.viewIfLoaded,
            let fromView = context.view(forKey: .from)
        else { return }
        let reduceMotion = UIAccessibility.isReduceMotionEnabled && !context.isInteractive
        let bounds = container.bounds
        let host = fromVC.navigationController?.view ?? container
        let screenshot = reduceMotion ? nil : (presetSnapshot ?? Self.photograph(host))
        presetSnapshot = nil
        let frame = context.finalFrame(for: toVC)
        toView.frame = frame.isEmpty ? bounds : frame
        container.addSubview(toView)
        toView.layoutIfNeeded()
        toVC.showFirstFrame()
        guard let screenshot, !reduceMotion else { return }
        if let navigation = fromVC.navigationController, !navigation.isNavigationBarHidden {
            let bar = navigation.navigationBar
            let rect = host.convert(bar.bounds, from: bar)
            if rect.width > 0, rect.height > 0 {
                let mask = UIView(frame: rect)
                mask.backgroundColor = toVC.view.backgroundColor ?? Theme.Color.background
                mask.isUserInteractionEnabled = false
                host.addSubview(mask)
                barMask = mask
            }
        }
        let picture = UIView(frame: host.bounds)
        picture.isUserInteractionEnabled = false
        picture.clipsToBounds = false
        let sharp = UIImageView(image: screenshot)
        sharp.frame = picture.bounds
        sharp.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sharp.contentMode = .scaleToFill
        picture.addSubview(sharp)
        var blurred: UIImageView?
        if !UIAccessibility.isReduceMotionEnabled,
            let image = Self.blurred(screenshot, radius: Self.blurRadius)
        {
            let view = UIImageView(image: image)
            view.frame = picture.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.contentMode = .scaleToFill
            view.alpha = 0
            picture.addSubview(view)
            blurred = view
        }
        host.addSubview(picture)
        self.picture = picture
        blurredView = blurred
    }

    private func completeWithoutAnimation(_ context: any UIViewControllerContextTransitioning) {
        if !didSetup {
            prepareIfNeeded(context)
        }
        context.completeTransition(!context.transitionWasCancelled)
        cleanup()
    }

    private func cancelWithoutAnimation(_ context: any UIViewControllerContextTransitioning) {
        context.cancelInteractiveTransition()
        context.completeTransition(false)
        cleanup()
    }

    private func animationCompleted() {
        guard let context = transitionContext else { return }
        let opened = settledOpen ?? !context.transitionWasCancelled
        let mask = barMask
        let reached = progress
        context.completeTransition(opened)
        MidgarLog.info(
            "terminal reveal \(opened ? "opened" : "cancelled") progress=\(String(format: "%.2f", reached))",
            category: .ui)
        if !opened {
            cleanup()
            restoreChatBar()
            return
        }
        cleanup(keepingBarMask: true)
        guard let mask else { return }
        if UIAccessibility.isReduceMotionEnabled {
            mask.removeFromSuperview()
            return
        }
        UIView.animate(
            withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            mask.alpha = 0
        } completion: { _ in
            mask.removeFromSuperview()
        }
    }

    /// A cancelled interactive push can leave the navigation bar holding the terminal's item even
    /// though the stack is the chat again; the chat's own items go back on the bar once more.
    private func restoreChatBar() {
        chat?.applyBarItems()
    }

    private func cleanup(keepingBarMask: Bool = false) {
        picture?.removeFromSuperview()
        picture = nil
        blurredView = nil
        if !keepingBarMask {
            barMask?.removeFromSuperview()
        }
        barMask = nil
        presetSnapshot = nil
        animator = nil
        transitionContext = nil
        pendingTerminal = nil
        pendingProgress = nil
        pendingRelease = nil
        didSetup = false
        isDragging = false
        isEnding = false
        settledOpen = nil
        wantsInteractiveStart = false
        progress = 0
    }

    private static func photograph(_ view: UIView) -> UIImage? {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = max(1, view.traitCollection.displayScale)
        format.opaque = false
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            view.drawHierarchy(in: bounds, afterScreenUpdates: false)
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

    private static func fingerForward(for view: UIView) -> CGFloat {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 : -1
    }

    private func horizontalScrollerKeepsSwipe(_ view: UIView?, forward: CGFloat) -> Bool {
        guard let chat, let root = chat.view else { return false }
        var current = view
        while let candidate = current, candidate !== root {
            if let scroll = candidate as? UIScrollView, scroll.isScrollEnabled,
                scroll.scrollsSideways, !scroll.isAtEnd(facing: forward)
            {
                return true
            }
            if candidate is UISlider || candidate is UISwitch { return true }
            current = candidate.superview
        }
        return false
    }

    private func isChrome(_ view: UIView?) -> Bool {
        guard let chat, let root = chat.view else { return false }
        var current = view
        while let candidate = current, candidate !== root {
            if candidate === chat.composer || candidate === chat.composerAccessories
                || candidate === chat.commandPalette || candidate === chat.banner
                || candidate === chat.liftScrim || candidate === chat.findBar
                || candidate is UIControl
            {
                return true
            }
            current = candidate.superview
        }
        return false
    }

    #if DEBUG
        /// Drives the reveal without a finger so a staged launch can photograph and check it.
        /// `progress` holds a paused interactive transition at that share; `open` or `cancel`
        /// carries it to an end.
        func stageReveal(at progress: CGFloat, ending: String? = nil) {
            guard canReveal else { return }
            motion = TerminalRevealMotion(width: Double(chat?.view.bounds.width ?? 390))
            guard beginInteractive() else { return }
            apply(progress: min(max(progress, 0), 1))
            guard let ending else { return }
            if ending == "open" {
                end(velocity: TerminalRevealMotion.flick, forcedCancel: false)
            } else if ending == "cancel" {
                end(velocity: -TerminalRevealMotion.flick, forcedCancel: false)
            } else {
                end(velocity: 0, forcedCancel: true)
            }
        }
    #endif
}

extension TerminalReveal: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, let chat, let host = chat.view else { return false }
        guard canReveal else { return false }
        let velocity = pan.velocity(in: host)
        let forward = Self.fingerForward(for: host)
        guard abs(velocity.x) > abs(velocity.y), velocity.x * forward > 0 else { return false }
        return !horizontalScrollerKeepsSwipe(touched, forward: forward)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === pan else { return true }
        touched = touch.view
        if isChrome(touch.view) { return false }
        guard let host = chat?.view else { return false }
        let forward = Self.fingerForward(for: host)
        guard !horizontalScrollerKeepsSwipe(touch.view, forward: forward) else { return false }
        return true
    }
}

extension UIScrollView {
    fileprivate var scrollsSideways: Bool {
        isScrollEnabled && contentSize.width + adjustedContentInset.left + adjustedContentInset.right > bounds.width + 0.5
    }

    fileprivate func isAtEnd(facing forward: CGFloat) -> Bool {
        guard forward < 0 else { return contentOffset.x <= -adjustedContentInset.left + 1 }
        return contentOffset.x >= contentSize.width + adjustedContentInset.right - bounds.width - 1
    }
}
