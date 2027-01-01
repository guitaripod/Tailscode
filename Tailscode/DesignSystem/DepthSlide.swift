import MidgarCore
import MidgarMediaUI
import TailscodeCore
import UIKit

/// What a `DepthSlide` asks of the two screens it moves between.
///
/// UIKit is never in the middle of a transition while a slide is under way: the route puts the screens
/// where the slide is going before it moves, and back if it returns, both at once and unanimated, and the
/// slide draws the way between.
@MainActor
protocol DepthSlideRoute: AnyObject {
    /// A short name for the log.
    var slideName: String { get }
    /// Whether a finger at the trailing edge may bring the page in now.
    func slideMayCover(_ slide: DepthSlide) -> Bool
    /// A finger came down at the edge, a moment before it is known to be a slide: the page may be
    /// made ready in it.
    func slideMayBegin(_ slide: DepthSlide)
    /// Puts the page on screen and hands both screens over, now or as soon as UIKit has it there;
    /// nothing when it did not come, such as when a gate turned it away.
    func slideCover(_ slide: DepthSlide, byFinger: Bool, stands: @escaping (DepthSlideScene?) -> Void)
    /// Whether a finger on the page may take it back off now.
    func slideMayUncover(_ slide: DepthSlide) -> Bool
    /// Gets the page ready to leave.
    func slideUncover(_ slide: DepthSlide, stands: @escaping (DepthSlideScene?) -> Void)
    /// The slide was let go of and is on its way: to the page, or to the screen under it. It may still
    /// be caught. The render server has the motion by then, so what takes the main thread a moment is not
    /// seen here, except a picture taken after screen updates: that starts every animation in the window
    /// again from its beginning, and the page that had all but gone is back where the finger let go of it.
    func slide(_ slide: DepthSlide, headsForPage toPage: Bool)
    /// The slide came to rest, on the page or on the screen under it, which has to be the one on screen
    /// when this returns.
    func slide(_ slide: DepthSlide, _ way: DepthSlide.Way, restedOnPage onPage: Bool)
    /// Whether a touch at the edge, on `view`, belongs to the screen rather than to the slide.
    func slide(_ slide: DepthSlide, keepsEdgeTouchOn view: UIView) -> Bool
    /// Whether a recognizer outside the page waits for the swipe back, as the system's back swipes
    /// do over the terminal.
    func slide(_ slide: DepthSlide, outranks other: UIGestureRecognizer) -> Bool
}

extension DepthSlideRoute {
    func slideMayBegin(_ slide: DepthSlide) {}
    func slide(_ slide: DepthSlide, headsForPage toPage: Bool) {}
    func slide(_ slide: DepthSlide, keepsEdgeTouchOn view: UIView) -> Bool { false }
    func slide(_ slide: DepthSlide, outranks other: UIGestureRecognizer) -> Bool { false }
}

/// How one screen comes over another in this app when a finger brings it in from the trailing
/// screen edge, and how it goes again. The page slides in under the finger, point for point, cut to
/// the display's own corners, a line of light along its leading edge and its shadow on the screen it
/// covers, which falls back out of focus (`DepthSlideStage`). Letting go hands the page to a spring
/// that starts at the finger's own speed and gives a little as it lands. Only the end is felt: one soft
/// thud as the page snaps into place, a lighter one as it leaves (`DepthSlideMotion.coverFeel`,
/// `uncoverFeel`). A swipe the other way anywhere on the page, or a button, plays the same frames
/// backwards.
///
/// It is never waited for. A finger that comes down while the page is still on its way takes hold of it
/// where it is, and carries it on or back.
///
/// It owns the gestures, the frames and the feel; a `DepthSlideRoute` says when a slide may start
/// and puts the screens in their places: a chat's terminal (`TerminalReveal`) and Home's Studio
/// (`StudioReveal`).
@MainActor
final class DepthSlide: NSObject {
    enum Way { case cover, uncover }

    private enum Phase { case rest, waiting, dragging, settling }

    private(set) weak var route: (any DepthSlideRoute)?
    private let entryPan = UIPanGestureRecognizer()
    private let exitPan = UIPanGestureRecognizer()
    private lazy var catcher = DepthSlideCatch(target: self, action: #selector(handleCatch(_:)))
    private(set) var way = Way.cover
    private var phase = Phase.rest
    private var motion = DepthSlideMotion(width: 390)
    private var byFinger = false
    private var lands = false
    private var progress = 0.0
    private var grip = 0.0
    private var catches = 0
    private var stage: DepthSlideStage?
    private let pace = FramePace()
    private var ending: Task<Void, Never>?
    private var landing: Task<Void, Never>?
    private var asked: CFTimeInterval = 0
    private var readying: Double = 0
    private var letGo: (velocity: Double, isCut: Bool)?

    private static let edgeWidth: CGFloat = 28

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
    var isBusy: Bool { phase != .rest }

    /// Listens for a finger at the trailing edge of `view`, which has to stay on screen for as long as
    /// the slide lasts, whichever screen is on it.
    func listenForEntry(on view: UIView) { Self.move(entryPan, to: view) }

    /// Listens for a sideways drag anywhere on `view` toward the trailing edge, which takes the page back
    /// off, under the same rule.
    func listenForExit(on view: UIView) { Self.move(exitPan, to: view) }

    func stopListening() {
        Self.move(entryPan, to: nil)
        Self.move(exitPan, to: nil)
    }

    private static func move(_ pan: UIPanGestureRecognizer, to view: UIView?) {
        guard pan.view !== view else { return }
        pan.view?.removeGestureRecognizer(pan)
        view?.addGestureRecognizer(pan)
    }

    /// Plays the slide by its spring alone, for a button or a key; false when the route would not have it.
    @discardableResult
    func play(_ way: Way) -> Bool {
        guard phase == .rest else { return false }
        begin(way, byFinger: false)
        return phase != .rest
    }

    /// Back to rest, with nothing dragged, landing or under way.
    private func clear() {
        ending?.cancel()
        ending = nil
        catcher.view?.removeGestureRecognizer(catcher)
        pace.letGo()
        stage = nil
        letGo = nil
        progress = 0
        phase = .rest
    }

    /// +1 when a finger moving right travels from the trailing edge toward the leading one.
    private static func trailingToLeading(for view: UIView) -> CGFloat {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 : -1
    }

    /// How far a point is from the edge the page comes in from.
    private static func fromTrailingEdge(_ point: CGPoint, in view: UIView) -> CGFloat {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? point.x : view.bounds.width - point.x
    }

    #if DEBUG
        /// Drives a slide without a finger so a staged launch can photograph and check it: held
        /// at `share`, then carried to an end when `ending` names one (`land` or `open`,
        /// `return` or `cancel`, anything else as a cancelled touch).
        func stage(_ way: Way, at share: CGFloat, ending: String?) {
            guard let route, !isBusy, way == .cover ? route.slideMayCover(self) : route.slideMayUncover(self)
            else { return }
            begin(way, byFinger: true)
            follow(Double(share) * motion.travel)
            guard let ending else { return }
            switch ending {
            case "land", "open": release(velocity: DepthSlideMotion.flick, isCut: false)
            case "return", "cancel": release(velocity: -DepthSlideMotion.flick, isCut: false)
            default: release(velocity: 0, isCut: true)
            }
        }

        /// Begins a slide the way a finger does, for `SlideBench`, which moves it and lets it go itself.
        func benchBegin(_ way: Way) {
            guard let route, !isBusy, way == .cover ? route.slideMayCover(self) : route.slideMayUncover(self)
            else { return }
            if way == .cover { route.slideMayBegin(self) }
            begin(way, byFinger: true)
        }

        func benchFollow(_ share: Double) { follow(share * motion.travel) }

        func benchRelease() { release(velocity: DepthSlideMotion.flick * 2, isCut: false) }

        /// Takes hold of a slide on its way without a finger, and lets it go the other way.
        func stageTurn() {
            guard phase == .settling else { return }
            let back = lands ? -1.0 : 1.0
            takeHold()
            release(velocity: back * DepthSlideMotion.flick, isCut: false)
        }
    #endif
}

/// Following a finger, and letting go of it.
extension DepthSlide {
    /// Has the route put the screens in their places. What a finger does until they stand is kept, and
    /// done then.
    private func begin(_ way: Way, byFinger: Bool) {
        guard let route else { return }
        self.way = way
        self.byFinger = byFinger
        lands = false
        progress = 0
        grip = 0
        catches = 0
        letGo = nil
        landing?.cancel()
        phase = .waiting
        asked = CACurrentMediaTime()
        HapticEngine.shared.prepare()
        watchForStart()
        let stands: (DepthSlideScene?) -> Void = { [weak self] scene in self?.start(scene) }
        switch way {
        case .cover: route.slideCover(self, byFinger: byFinger, stands: stands)
        case .uncover: route.slideUncover(self, stands: stands)
        }
    }

    /// A page that was asked for and never stood would leave the slide waiting on nothing, every later
    /// swipe refused; it lets go after a moment.
    private func watchForStart() {
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled, self.phase == .waiting else { return }
            MidgarLog.error("slide \(self.route?.slideName ?? "?") never started", category: .ui)
            let way = self.way
            self.clear()
            self.route?.slide(self, way, restedOnPage: way == .uncover)
        }
    }

    private func start(_ scene: DepthSlideScene?) {
        guard phase == .waiting else { return }
        ending?.cancel()
        guard let scene, let stage = DepthSlideStage(scene) else { return clear() }
        self.stage = stage
        motion = DepthSlideMotion(width: Double(stage.width))
        if let window = stage.window { pace.hold(on: window) }
        stage.place(share)
        phase = .dragging
        stage.window?.addGestureRecognizer(catcher)
        readying = CACurrentMediaTime() - asked
        if !byFinger { return settle(velocity: 0, landing: true) }
        guard let letGo else { return }
        self.letGo = nil
        release(velocity: letGo.velocity, isCut: letGo.isCut)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let host = gesture.view else { return }
        let way: Way = gesture === entryPan ? .cover : .uncover
        let frame = host.window ?? host
        let toward = Self.trailingToLeading(for: host) * (way == .cover ? 1 : -1)
        let distance = Double(gesture.translation(in: frame).x * toward)
        let velocity = Double(gesture.velocity(in: frame).x * toward)
        if gesture.state == .began {
            guard phase == .rest else { return }
            begin(way, byFinger: true)
            follow(distance)
            return
        }
        guard byFinger, way == self.way else { return }
        hand(gesture.state, distance: distance, velocity: velocity)
    }

    /// A finger on a page that is still on its way, which it stops at once and moves from there.
    @objc private func handleCatch(_ gesture: DepthSlideCatch) {
        guard let host = gesture.view else { return }
        let toward = Self.trailingToLeading(for: host) * (way == .cover ? 1 : -1)
        if gesture.state == .began {
            guard phase == .settling else { return }
            takeHold()
            return
        }
        hand(gesture.state, distance: Double(gesture.travelled * toward), velocity: Double(gesture.speed * toward))
    }

    private func hand(_ state: UIGestureRecognizer.State, distance: Double, velocity: Double) {
        guard phase == .dragging || phase == .waiting, letGo == nil else { return }
        switch state {
        case .changed: follow(distance)
        case .ended: release(velocity: velocity, isCut: false)
        case .cancelled, .failed: release(velocity: 0, isCut: catches == 0)
        default: break
        }
    }

    private func takeHold() {
        guard let stage else { return }
        ending?.cancel()
        landing?.cancel()
        let share = stage.share
        stage.place(share)
        progress = way == .cover ? Double(share) : 1 - Double(share)
        grip = progress
        catches += 1
        phase = .dragging
    }

    private func follow(_ distance: Double) {
        guard phase == .dragging || phase == .waiting else { return }
        progress = motion.progress(translation: distance, from: grip)
        stage?.place(share)
    }

    /// How much of the window the page covers.
    private var share: CGFloat { CGFloat(way == .cover ? progress : 1 - progress) }

    /// Lets go: lands the slide or sends it back on a spring that starts at the finger's speed, a
    /// little springy only for a page landing on its place.
    private func release(velocity: Double, isCut: Bool) {
        guard phase == .dragging else {
            letGo = (velocity, isCut)
            return
        }
        settle(velocity: velocity, landing: !isCut && motion.lands(progress: progress, velocity: velocity))
    }

    private func settle(velocity: Double, landing: Bool) {
        guard let stage else { return }
        phase = .settling
        lands = landing
        let target = landing ? 1.0 : 0
        let toPage = (way == .cover) == landing
        let spring = toPage && way == .cover ? DepthSlideMotion.arriving : DepthSlideMotion.leaving
        let flight = motion.flight(from: progress, to: target, velocity: velocity, on: spring)
        stage.settle(
            from: share, to: toPage ? 1 : 0,
            start: motion.springStart(from: progress, to: target, velocity: velocity), spring: spring,
            seconds: flight.rest)
        if landing { feelLanding(after: flight.arrival) }
        CATransaction.flush()
        route?.slide(self, headsForPage: toPage)
        ending?.cancel()
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(flight.rest), tolerance: .zero)
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    /// The one thud of the slide reaching its end, when it gets there: soft as the page snaps into
    /// place, lighter as it leaves, the same however it was thrown.
    private func feelLanding(after delay: TimeInterval) {
        landing?.cancel()
        let strength = way == .cover ? DepthSlideMotion.coverFeel : DepthSlideMotion.uncoverFeel
        landing = Task {
            try? await Task.sleep(for: .seconds(delay), tolerance: .zero)
            guard !Task.isCancelled else { return }
            Theme.Haptics.land(strength: strength)
        }
    }

    /// The route's screens and the slide change over in one turn of the run loop, so nothing between
    /// them is ever drawn.
    private func finish() {
        guard phase == .settling, let stage else { return }
        let onPage = (way == .cover) == lands
        let how = byFinger || catches > 0 ? String(format: " let go at %.2f", progress) : " by button"
        MidgarLog.info(
            "slide \(route?.slideName ?? "?") \(way == .cover ? "cover" : "uncover") \(lands ? "landed" : "returned")"
                + how + (catches > 0 ? " caught=\(catches)" : "") + String(format: " ready=%.0fms", readying * 1000),
            category: .ui)
        clear()
        UIView.performWithoutAnimation {
            route?.slide(self, way, restedOnPage: onPage)
            stage.takeDown(onPage: onPage)
        }
    }
}

extension DepthSlide: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let host = gestureRecognizer.view, let route, !isBusy else { return false }
        let point = touch.location(in: host)
        if gestureRecognizer === entryPan {
            guard Self.fromTrailingEdge(point, in: host) <= Self.edgeWidth, route.slideMayCover(self) else { return false }
            if let touched = touch.view, route.slide(self, keepsEdgeTouchOn: touched) { return false }
            route.slideMayBegin(self)
            return true
        }
        guard gestureRecognizer === exitPan, route.slideMayUncover(self) else { return false }
        let fromLeadingEdge = host.bounds.width - Self.fromTrailingEdge(point, in: host)
        guard fromLeadingEdge > Self.edgeWidth, let touched = touch.view else { return true }
        return !Self.keepsSwipeBack(touched, on: host)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let host = pan.view, let route, !isBusy
        else { return false }
        let heading = Self.heading(of: pan, in: host)
        guard abs(heading.x) > abs(heading.y) * 1.2 else { return false }
        let toward = Self.trailingToLeading(for: host)
        if pan === entryPan { return heading.x * toward > 0 && route.slideMayCover(self) }
        return pan === exitPan && heading.x * toward < 0 && route.slideMayUncover(self)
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
    /// switch, a 3D model, a stage with a picture before the one it shows, or a strip that scrolls
    /// sideways and still has room to scroll the way the swipe back goes. A finger that starts at the
    /// very edge of the screen is never theirs.
    private static func keepsSwipeBack(_ view: UIView, on surface: UIView) -> Bool {
        let backward = -trailingToLeading(for: surface)
        var current: UIView? = view
        while let candidate = current, candidate !== surface {
            if candidate is UISlider || candidate is UISwitch || candidate is Model3DFrameView { return true }
            if let shown = candidate as? MediaStageView, shown.canStep?(-1) == true { return true }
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
