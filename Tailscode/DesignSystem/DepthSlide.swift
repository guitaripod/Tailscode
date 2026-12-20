import MidgarCore
import TailscodeCore
import UIKit

/// What a `DepthSlide` asks of the two screens it moves between, and of the push or presentation
/// it rides on.
@MainActor
protocol DepthSlideRoute: AnyObject {
    /// A short name for the log.
    var slideName: String { get }
    /// Whether a finger at the trailing edge may bring the page in now.
    func slideMayCover(_ slide: DepthSlide) -> Bool
    /// Starts the push or the presentation the page comes in on, with the slide standing as its
    /// transition; false when it did not start, such as when a gate turned it away.
    func slideCover(_ slide: DepthSlide, byFinger: Bool) -> Bool
    /// Whether a finger on the page may take it back off now.
    func slideMayUncover(_ slide: DepthSlide) -> Bool
    /// Starts the pop or the dismissal the page goes back off on.
    func slideUncover(_ slide: DepthSlide)
    /// The screen the page covers, as it stands on screen, which is pictured falling back.
    func slideGround(_ slide: DepthSlide) -> UIView?
    /// The colour of the page's trailing edge, laid behind it in case a throw carries it past.
    func slidePageColor(_ slide: DepthSlide) -> UIColor
    /// The page is about to be drawn for the first time, at its place, before it moves.
    func slide(_ slide: DepthSlide, willShow page: UIViewController)
    /// The slide came to rest: on the page, or back on the screen under it.
    func slide(_ slide: DepthSlide, restedOnPage onPage: Bool)
    /// Whether a touch at the edge, on `view`, belongs to the screen rather than to the slide.
    func slide(_ slide: DepthSlide, keepsEdgeTouchOn view: UIView) -> Bool
    /// Whether a recognizer outside the page waits for the swipe back, as the system's back swipes
    /// do over the terminal.
    func slide(_ slide: DepthSlide, outranks other: UIGestureRecognizer) -> Bool
}

extension DepthSlideRoute {
    func slide(_ slide: DepthSlide, willShow page: UIViewController) {}
    func slide(_ slide: DepthSlide, keepsEdgeTouchOn view: UIView) -> Bool { false }
    func slide(_ slide: DepthSlide, outranks other: UIGestureRecognizer) -> Bool { false }
}

/// How one screen comes over another in this app when a finger brings it in from the trailing
/// screen edge, and how it goes again. The page slides in under the finger, point for point, its
/// leading corners rounded and its shadow on the screen it covers, which falls back out of focus
/// (smaller, blurred, shaded and drawn a little toward the leading edge, its corners rounding like a
/// card's). The drag drives a paused property animator, so it can be reversed before it lands; it
/// ticks once as it passes the point where letting go would land it, and letting go hands the page
/// to a spring that starts at the finger's own speed and gives a little as it lands, with a thud as
/// hard as it was thrown (`DepthSlideMotion`). A swipe the other way anywhere on the page, or a
/// button, plays the same frames backwards.
///
/// It owns the gestures, the frames and the feel; a `DepthSlideRoute` says when a slide may start
/// and performs the push or presentation it rides on: a chat's terminal (`TerminalReveal`) and the
/// Agents board over Home (`AgentsDrawer`).
@MainActor
final class DepthSlide: NSObject {
    enum Way { case cover, uncover }

    private(set) weak var route: (any DepthSlideRoute)?
    private let entryPan = UIPanGestureRecognizer()
    private let exitPan = UIPanGestureRecognizer()
    private(set) var way = Way.cover
    private var motion = DepthSlideMotion(width: 390)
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
    private var stage: DepthSlideStage?
    private var didCompose = false
    private var landing: Task<Void, Never>?
    private var startWatch: Task<Void, Never>?

    private static let coverDuration: TimeInterval = 0.5
    private static let restDuration: TimeInterval = 0.42
    /// How springy a page is as it lands on its place; everything else comes to rest without a bounce.
    private static let landingDamping: CGFloat = 0.84
    /// When a page sent by a button is felt to land, a little before its spring settles.
    private static let buttonArrival: TimeInterval = 0.26
    private static let edgeWidth: CGFloat = 24

    init(route: any DepthSlideRoute) {
        self.route = route
        super.init()
        for pan in [entryPan, exitPan] {
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.addTarget(self, action: #selector(handlePan(_:)))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Whether a slide is being dragged, is landing, or has a transition under way.
    var isBusy: Bool { isDragging || isEnding || transitionContext != nil }

    /// Listens for a finger at the trailing edge of `view`, the screen the page comes over.
    func installEntry(on view: UIView) {
        guard entryPan.view !== view else { return }
        entryPan.view?.removeGestureRecognizer(entryPan)
        view.addGestureRecognizer(entryPan)
    }

    func removeEntry() {
        entryPan.view?.removeGestureRecognizer(entryPan)
    }

    /// The page stands on screen: a sideways drag on it toward the trailing edge takes it back off.
    func pageAppeared(_ view: UIView) {
        guard exitPan.view !== view else { return }
        exitPan.view?.removeGestureRecognizer(exitPan)
        view.addGestureRecognizer(exitPan)
    }

    /// The animator for a push or presentation of the page, or a pop or dismissal of it, asked by
    /// the navigation or transitioning delegate the route stands in. A finger's slide answers only
    /// for its own way; anything else (a button, a key, the back button) gets a fresh slide played by
    /// its spring alone, unless another slide is still moving.
    func animation(for way: Way) -> (any UIViewControllerAnimatedTransitioning)? {
        if drivesInteractively { return way == self.way && transitionContext == nil ? self : nil }
        guard !isBusy else { return nil }
        prepare(way, interactive: false, width: motion.travel)
        return self
    }

    func interaction(
        for animator: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        animator === self && drivesInteractively ? self : nil
    }

    private func prepare(_ way: Way, interactive: Bool, width: Double) {
        self.way = way
        motion = DepthSlideMotion(width: width)
        drivesInteractively = interactive
        isDragging = interactive
        isEnding = false
        progress = 0
        pendingProgress = nil
        pendingRelease = nil
        crossedCommit = false
        settledFinished = nil
        landing?.cancel()
        if interactive { HapticEngine.shared.prepare() }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let host = gesture.view else { return }
        let toward = gesture === entryPan ? Self.trailingToLeading(for: host) : -Self.trailingToLeading(for: host)
        let distance = gesture.translation(in: host).x * toward
        let velocity = gesture.velocity(in: host).x * toward
        switch gesture.state {
        case .began:
            guard startDrag(with: gesture) else { return }
            follow(distance)
        case .changed:
            guard isDragging else { return }
            follow(distance)
        case .ended:
            guard isDragging else { return }
            release(velocity: velocity, forcedCancel: false)
        case .cancelled, .failed:
            guard isDragging else { return }
            release(velocity: 0, forcedCancel: true)
        default:
            break
        }
    }

    private func startDrag(with gesture: UIPanGestureRecognizer) -> Bool {
        guard let route, !isBusy, let host = gesture.view else { return false }
        let width = Double(host.window?.bounds.width ?? host.bounds.width)
        if gesture === entryPan {
            guard route.slideMayCover(self) else { return false }
            prepare(.cover, interactive: true, width: width)
            guard route.slideCover(self, byFinger: true) else {
                clear()
                return false
            }
        } else {
            guard route.slideMayUncover(self) else { return false }
            prepare(.uncover, interactive: true, width: width)
            route.slideUncover(self)
        }
        watchForStart()
        return true
    }

    /// A route that said it started but whose transition never came would leave the slide waiting
    /// on nothing, every later swipe refused; it lets go after a moment.
    private func watchForStart() {
        startWatch?.cancel()
        startWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled, self.transitionContext == nil, self.drivesInteractively else { return }
            MidgarLog.error("slide \(self.route?.slideName ?? "?") never started", category: .ui)
            self.clear()
        }
    }

    private func follow(_ distance: CGFloat) {
        let next = CGFloat(motion.progress(translation: Double(distance)))
        let commit = CGFloat(DepthSlideMotion.commitShare)
        if !crossedCommit, next >= commit {
            crossedCommit = true
            Theme.Haptics.selection()
        } else if crossedCommit, next < commit * 0.6 {
            crossedCommit = false
        }
        apply(next)
    }

    private func apply(_ next: CGFloat) {
        progress = next
        guard let context = transitionContext, let animator else {
            pendingProgress = next
            return
        }
        animator.fractionComplete = next
        context.updateInteractiveTransition(next)
    }

    /// Lets go: lands the slide or sends it back on a spring that starts at the finger's speed, a
    /// little springy only for a page landing on its place.
    private func release(velocity: CGFloat, forcedCancel: Bool) {
        guard let context = transitionContext, let animator else {
            pendingRelease = (velocity, forcedCancel)
            return
        }
        isDragging = false
        isEnding = true
        let lands = !forcedCancel && motion.lands(progress: Double(progress), velocity: Double(velocity))
        settledFinished = lands
        if lands {
            context.finishInteractiveTransition()
        } else {
            context.cancelInteractiveTransition()
        }
        animator.pauseAnimation()
        animator.isReversed = !lands
        let target: Double = lands ? 1 : 0
        let start = motion.springStart(from: Double(progress), to: target, velocity: Double(velocity))
        let landsOnPage = lands && way == .cover
        let springy = landsOnPage && !UIAccessibility.isReduceMotionEnabled
        let spring = UISpringTimingParameters(
            dampingRatio: springy ? Self.landingDamping : 1, initialVelocity: CGVector(dx: start, dy: 0))
        let left = Double(lands ? 1 - progress : progress)
        let seconds = (landsOnPage ? Self.coverDuration : Self.restDuration) * (0.45 + 0.55 * left)
        animator.continueAnimation(
            withTimingParameters: spring, durationFactor: CGFloat(seconds / max(animator.duration, 0.01)))
        if landsOnPage {
            feelLanding(
                after: motion.arrival(from: Double(progress), to: 1, velocity: Double(velocity)),
                velocity: Double(velocity))
        }
    }

    /// The thud of the page reaching its place, when it gets there, harder the faster it was thrown.
    private func feelLanding(after delay: TimeInterval, velocity: Double) {
        landing?.cancel()
        let strength = DepthSlideMotion.landing(velocity: velocity)
        landing = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            Theme.Haptics.land(strength: strength)
        }
    }

    private func compose(_ context: any UIViewControllerContextTransitioning) {
        guard !didCompose else { return }
        didCompose = true
        transitionContext = context
        startWatch?.cancel()
        let container = context.containerView
        motion = DepthSlideMotion(width: Double(container.bounds.width))
        let pageKey: UITransitionContextViewControllerKey = way == .cover ? .to : .from
        guard let pageController = context.viewController(forKey: pageKey) else { return }
        let page = context.view(forKey: way == .cover ? .to : .from) ?? pageController.view!
        let placed = way == .cover ? context.finalFrame(for: pageController) : context.initialFrame(for: pageController)
        let pageFrame = placed.isEmpty ? container.bounds : placed
        let ground = groundView(in: context)
        let picture = ground.flatMap { DepthSlideStage.picture(of: $0.view, drawnAlready: $0.drawnAlready) }
        let pictureFrame = ground.map { $0.view.convert($0.view.bounds, to: container) } ?? container.bounds
        if way == .cover { route?.slide(self, willShow: pageController) }
        let stage = DepthSlideStage(
            container: container, page: page, pageFrame: pageFrame, picture: picture, pictureFrame: pictureFrame,
            color: route?.slidePageColor(self) ?? .black)
        page.layoutIfNeeded()
        stage.pose(for: way, reduceMotion: UIAccessibility.isReduceMotionEnabled)
        self.stage = stage
    }

    /// The screen the page covers, to be pictured. On the way back from a push it is the screen the
    /// pop returns to, put back into the container under everything before it is pictured; a screen
    /// a presentation left in its window is pictured where it stands.
    private func groundView(
        in context: any UIViewControllerContextTransitioning
    ) -> (view: UIView, drawnAlready: Bool)? {
        if way == .uncover, let back = context.view(forKey: .to), back.window == nil,
            let backController = context.viewController(forKey: .to)
        {
            let placed = context.finalFrame(for: backController)
            back.frame = placed.isEmpty ? context.containerView.bounds : placed
            context.containerView.insertSubview(back, at: 0)
            back.layoutIfNeeded()
            return (back, false)
        }
        return route?.slideGround(self).map { ($0, true) }
    }

    private func animationCompleted() {
        guard let context = transitionContext else { return }
        let finished = settledFinished ?? !context.transitionWasCancelled
        let reached = progress
        let way = self.way
        let byFinger = settledFinished != nil
        stage?.takeDown(into: context.containerView)
        stage = nil
        context.completeTransition(finished)
        clear()
        MidgarLog.info(
            "slide \(route?.slideName ?? "?") \(way == .cover ? "cover" : "uncover") \(finished ? "landed" : "returned")"
                + (byFinger ? " let go at \(String(format: "%.2f", reached))" : " by button"),
            category: .ui)
        route?.slide(self, restedOnPage: (way == .cover) == finished)
    }

    /// Back to rest, with nothing dragged, landing or under way.
    private func clear() {
        startWatch?.cancel()
        startWatch = nil
        animator = nil
        transitionContext = nil
        stage = nil
        didCompose = false
        isDragging = false
        isEnding = false
        drivesInteractively = false
        settledFinished = nil
        pendingProgress = nil
        pendingRelease = nil
        progress = 0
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
        /// Drives a slide without a finger so a staged launch can photograph and check it: held
        /// paused at `share`, then carried to an end when `ending` names one (`land` or `open`,
        /// `return` or `cancel`, anything else as a cancelled touch).
        func stage(_ way: Way, at share: CGFloat, ending: String?) {
            guard let route, !isBusy, way == .cover ? route.slideMayCover(self) : route.slideMayUncover(self)
            else { return }
            prepare(way, interactive: true, width: Double(route.slideGround(self)?.window?.bounds.width ?? 390))
            switch way {
            case .cover:
                guard route.slideCover(self, byFinger: false) else {
                    clear()
                    return
                }
            case .uncover:
                route.slideUncover(self)
            }
            watchForStart()
            apply(min(max(share, 0), 1))
            guard let ending else { return }
            switch ending {
            case "land", "open": release(velocity: CGFloat(DepthSlideMotion.flick), forcedCancel: false)
            case "return", "cancel": release(velocity: -CGFloat(DepthSlideMotion.flick), forcedCancel: false)
            default: release(velocity: 0, forcedCancel: true)
            }
        }
    #endif
}

extension DepthSlide: UIViewControllerAnimatedTransitioning, UIViewControllerInteractiveTransitioning {
    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        way == .cover ? Self.coverDuration : Self.restDuration
    }

    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        guard !transitionContext.isInteractive else { return }
        compose(transitionContext)
        guard let property = interruptibleAnimator(using: transitionContext) as? UIViewPropertyAnimator else {
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            clear()
            return
        }
        property.startAnimation()
        if way == .cover { feelLanding(after: Self.buttonArrival, velocity: 0) }
    }

    func interruptibleAnimator(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> any UIViewImplicitlyAnimating {
        if let animator { return animator }
        compose(transitionContext)
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let interactive = transitionContext.isInteractive
        let timing: UITimingCurveProvider =
            interactive
            ? UICubicTimingParameters(animationCurve: .linear)
            : UISpringTimingParameters(dampingRatio: way == .cover && !reduceMotion ? Self.landingDamping : 1)
        let property = UIViewPropertyAnimator(
            duration: transitionDuration(using: transitionContext), timingParameters: timing)
        property.scrubsLinearly = true
        let way = self.way
        property.addAnimations { [weak self] in self?.stage?.frames(for: way, reduceMotion: reduceMotion) }
        property.addAnimations { [weak self] in self?.stage?.focus(for: way) }
        property.addCompletion { [weak self] _ in self?.animationCompleted() }
        animator = property
        return property
    }

    func startInteractiveTransition(_ transitionContext: any UIViewControllerContextTransitioning) {
        self.transitionContext = transitionContext
        guard let property = interruptibleAnimator(using: transitionContext) as? UIViewPropertyAnimator else {
            transitionContext.cancelInteractiveTransition()
            transitionContext.completeTransition(false)
            clear()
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
                self.release(velocity: release.velocity, forcedCancel: release.forcedCancel)
            }
        }
    }
}

extension DepthSlide: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let host = gestureRecognizer.view, let route, !isBusy else { return false }
        if gestureRecognizer === entryPan {
            let point = touch.location(in: host)
            guard Self.isTrailingEdge(point, in: host), route.slideMayCover(self) else { return false }
            if let touched = touch.view, route.slide(self, keepsEdgeTouchOn: touched) { return false }
            edgeStart = point
            return true
        }
        guard gestureRecognizer === exitPan else { return false }
        guard let touched = touch.view else { return true }
        return !Self.keepsSwipeBack(touched, on: host)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let host = pan.view, let route, !isBusy
        else { return false }
        let heading = Self.heading(of: pan, in: host)
        guard abs(heading.x) > abs(heading.y) * 1.2 else { return false }
        let toward = Self.trailingToLeading(for: host)
        if pan === entryPan {
            guard let start = edgeStart, Self.isTrailingEdge(start, in: host), route.slideMayCover(self)
            else { return false }
            return heading.x * toward > 0
        }
        guard pan === exitPan, route.slideMayUncover(self) else { return false }
        return heading.x * toward < 0
    }

    /// The edge and the swipe back are the slide's: a drag inside the screen it listens on (a list's
    /// scrolling, a box's own swipe) waits until a sideways drag has been ruled out, and so does
    /// anything the route ranks below it.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === entryPan || gestureRecognizer === exitPan,
            let surface = gestureRecognizer.view
        else { return false }
        if gestureRecognizer === exitPan, route?.slide(self, outranks: other) == true { return true }
        return other is UIPanGestureRecognizer && other.view?.isDescendant(of: surface) == true
    }

    /// Which way a drag is going as it begins: the distance it has come, which a slow, deliberate
    /// drag has even when its speed reads as nothing, or its speed when it has not moved yet.
    private static func heading(of pan: UIPanGestureRecognizer, in view: UIView) -> CGPoint {
        let moved = pan.translation(in: view)
        return moved == .zero ? pan.velocity(in: view) : moved
    }

    /// Whether something under the finger on the page keeps a sideways drag for itself: a slider, a
    /// switch, or a strip that scrolls sideways and still has room to scroll the way the swipe back
    /// goes.
    private static func keepsSwipeBack(_ view: UIView, on surface: UIView) -> Bool {
        let backward = -trailingToLeading(for: surface)
        var current: UIView? = view
        while let candidate = current, candidate !== surface {
            if candidate is UISlider || candidate is UISwitch { return true }
            if let strip = candidate as? UIScrollView, strip.isScrollEnabled {
                let inset = strip.adjustedContentInset
                let across = strip.contentSize.width + inset.left + inset.right > strip.bounds.width + 0.5
                let atStart =
                    backward > 0
                    ? strip.contentOffset.x <= -inset.left + 1
                    : strip.contentOffset.x >= strip.contentSize.width + inset.right - strip.bounds.width - 1
                if across, !atStart { return true }
            }
            current = candidate.superview
        }
        return false
    }
}
