import MidgarCore
import TailscodeCore
import UIKit

/// The Studio waiting at the trailing edge: its screen is made once, parked just off the
/// trailing edge of the screen under it (the right edge in a left-to-right language), and a
/// finger in from that edge drags it in point for point, the screen beneath falling back out
/// of focus behind it. Let go and a spring, starting at the finger's own speed, lands it or
/// sends it back; a swipe the other way on the Studio takes it back off the same way. The
/// frames and the feel are `DepthSlideStage`'s and `DepthSlideMotion`'s, the same ones a
/// finger slide used to ride on a presentation; what is different is that nothing is
/// presented or dismissed, so the Studio is already there, warm, when the finger arrives,
/// and the way back is the same way in, reversed.
///
/// A chat and Home both come in through here; `atRest` says when the edge is the Studio's on
/// a screen that is alone in front, with nothing over it.
@MainActor
final class StudioReveal: NSObject {
    private weak var presenter: UIViewController?
    private weak var studio: StudioNavigationController?
    private let atRest: @MainActor () -> Bool
    private let entryPan = UIPanGestureRecognizer()
    private let exitPan = UIPanGestureRecognizer()
    private var way = DepthSlide.Way.cover
    private var motion = DepthSlideMotion(width: 390)
    private var progress: CGFloat = 0
    private var stage: DepthSlideStage?
    private var animator: UIViewPropertyAnimator?
    private var lands = false
    private var isOpen = false
    private var isBusy = false
    private var landing: Task<Void, Never>?

    private static let coverDuration: TimeInterval = 0.5
    private static let restDuration: TimeInterval = 0.42
    private static let landingDamping: CGFloat = 0.84
    private static let edgeWidth: CGFloat = 24

    init(presenter: UIViewController, atRest: @escaping @MainActor () -> Bool) {
        self.presenter = presenter
        self.atRest = atRest
        super.init()
        for pan in [entryPan, exitPan] {
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.addTarget(self, action: #selector(handlePan(_:)))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Listens for a finger at the trailing edge, and parks the Studio just off it.
    func install(in view: UIView) {
        guard entryPan.view !== view else { return }
        entryPan.view?.removeGestureRecognizer(entryPan)
        view.addGestureRecognizer(entryPan)
        ensureStudio(in: view)
        if let studio, !isOpen { park(studio, in: view) }
    }

    func uninstall() {
        guard !isBusy else { return }
        entryPan.view?.removeGestureRecognizer(entryPan)
        exitPan.view?.removeGestureRecognizer(exitPan)
        if isOpen, let studio {
            park(studio, in: presenter?.view)
            isOpen = false
        }
    }

    /// The Studio, made once and parked off the trailing edge of `view`, so the first swipe
    /// in meets a warm screen instead of a presentation starting cold.
    private func ensureStudio(in view: UIView) {
        guard studio == nil, let presenter else { return }
        let screen = StudioNavigationController(lane: StudioDoorLight.now.lane)
        studio = screen
        presenter.addChild(screen)
        view.addSubview(screen.view)
        screen.didMove(toParent: presenter)
        park(screen, in: view)
    }

    /// Just off the trailing edge, out of reach and out of the way until a finger brings it in.
    private func park(_ screen: StudioNavigationController, in view: UIView?) {
        guard let view else { return }
        let forward = Self.forward(for: view)
        screen.view.frame = CGRect(
            x: forward * view.bounds.width, y: 0, width: view.bounds.width, height: view.bounds.height)
        screen.view.isUserInteractionEnabled = false
        screen.view.accessibilityElementsHidden = true
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let host = gesture.view else { return }
        let toward = Self.trailingToLeading(for: host)
        let distance = gesture === entryPan ? gesture.translation(in: host).x * toward : -gesture.translation(in: host).x * toward
        let velocity = gesture === entryPan ? gesture.velocity(in: host).x * toward : -gesture.velocity(in: host).x * toward
        switch gesture.state {
        case .began:
            guard beginSlide(with: gesture) else { return }
            follow(distance)
        case .changed:
            guard isBusy else { return }
            follow(distance)
        case .ended:
            guard isBusy else { return }
            release(velocity: velocity, forcedCancel: false)
        case .cancelled, .failed:
            guard isBusy else { return }
            release(velocity: 0, forcedCancel: true)
        default:
            break
        }
    }

    private func beginSlide(with gesture: UIPanGestureRecognizer) -> Bool {
        guard let presenter, let host = gesture.view, !isBusy else { return false }
        if gesture === entryPan {
            guard !isOpen, atRest(), presenter.presentedViewController == nil,
                StudioNavigationController.standing(in: presenter) == nil, host.window != nil
            else { return false }
            ensureStudio(in: host)
            way = .cover
        } else {
            guard isOpen, let studio, studio.presentedViewController == nil, host.window != nil else { return false }
            way = .uncover
        }
        guard let studio else { return false }
        isBusy = true
        progress = 0
        motion = DepthSlideMotion(width: Double(host.window?.bounds.width ?? host.bounds.width))
        HapticEngine.shared.prepare()
        if way == .cover { presenter.view.endEditing(true) }
        compose(in: presenter.view, page: studio.view)
        return true
    }

    /// The stage for this slide: a picture of the screen under, falling back out of focus,
    /// and the live Studio in a carrier over it, posed at the way's start.
    private func compose(in host: UIView, page: UIView) {
        guard let studio else { return }
        let picture: UIView?
        if way == .cover {
            picture = host.snapshotView(afterScreenUpdates: true)
        } else {
            page.removeFromSuperview()
            picture = host.snapshotView(afterScreenUpdates: true)
        }
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let stage = DepthSlideStage(
            container: host, page: page, pageFrame: host.bounds, picture: picture,
            pictureFrame: host.bounds, color: studio.view.backgroundColor ?? .black)
        stage.pose(for: way, reduceMotion: reduceMotion)
        self.stage = stage
        let property = UIViewPropertyAnimator(
            duration: way == .cover ? Self.coverDuration : Self.restDuration,
            timingParameters: UICubicTimingParameters(animationCurve: .linear))
        property.scrubsLinearly = true
        property.addAnimations { stage.frames(for: self.way, reduceMotion: reduceMotion) }
        property.addAnimations { stage.focus(for: self.way) }
        property.addCompletion { [weak self] _ in self?.finishSlide() }
        property.pauseAnimation()
        animator = property
    }

    private func follow(_ distance: CGFloat) {
        progress = CGFloat(motion.progress(translation: Double(distance)))
        animator?.fractionComplete = progress
    }

    /// Lets go: lands the slide or sends it back on a spring that starts at the finger's speed.
    private func release(velocity: CGFloat, forcedCancel: Bool) {
        guard let animator else { return }
        lands = !forcedCancel && motion.lands(progress: Double(progress), velocity: Double(velocity))
        animator.pauseAnimation()
        animator.isReversed = !lands
        let target: Double = lands ? 1 : 0
        let start = motion.springStart(from: Double(progress), to: target, velocity: Double(velocity))
        let springy = lands && way == .cover && !UIAccessibility.isReduceMotionEnabled
        let spring = UISpringTimingParameters(
            dampingRatio: springy ? Self.landingDamping : 1, initialVelocity: CGVector(dx: start, dy: 0))
        let left = Double(lands ? 1 - progress : progress)
        let seconds = (lands ? Self.coverDuration : Self.restDuration) * (0.45 + 0.55 * left)
        animator.continueAnimation(
            withTimingParameters: spring, durationFactor: CGFloat(seconds / max(animator.duration, 0.01)))
        if lands {
            feelLanding(after: motion.arrival(from: Double(progress), to: 1, velocity: Double(velocity)))
        }
    }

    private func finishSlide() {
        guard let studio, let presenter else { return }
        stage?.takeDown(into: presenter.view)
        stage = nil
        animator = nil
        isBusy = false
        let landed = lands
        lands = false
        progress = 0
        switch (way, landed) {
        case (.cover, true):
            isOpen = true
            StudioEdgeGlint.found()
            studio.view.isUserInteractionEnabled = true
            studio.view.accessibilityElementsHidden = false
            exitPan.view?.removeGestureRecognizer(exitPan)
            studio.view.addGestureRecognizer(exitPan)
        case (.cover, false), (.uncover, true):
            isOpen = false
            exitPan.view?.removeGestureRecognizer(exitPan)
            park(studio, in: presenter.view)
        case (.uncover, false):
            break
        }
        MidgarLog.info(
            "studio \(way == .cover ? "cover" : "uncover") \(landed ? "landed" : "returned")",
            category: .ui)
    }

    private func feelLanding(after delay: TimeInterval) {
        landing?.cancel()
        let strength = way == .cover ? DepthSlideMotion.coverFeel : DepthSlideMotion.uncoverFeel
        landing = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            Theme.Haptics.land(strength: strength)
        }
    }

    /// +1 when the trailing edge is on the right, the Studio waiting there.
    private static func forward(for view: UIView) -> CGFloat {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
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
        /// Drives a slide without a finger so a staged launch can photograph and check it.
        /// `share` holds it paused at that share, then `ending` carries it to an end.
        func stageOpen(at share: CGFloat, ending: String?) {
            stage(.cover, at: share, ending: ending)
        }

        func stageClose(at share: CGFloat, ending: String?) {
            stage(.uncover, at: share, ending: ending)
        }

        private func stage(_ way: DepthSlide.Way, at share: CGFloat, ending: String?) {
            guard let presenter, let host = entryPan.view ?? exitPan.view, !isBusy else { return }
            guard way == .cover
                ? !isOpen && atRest() && presenter.presentedViewController == nil
                : isOpen && studio?.presentedViewController == nil
            else { return }
            ensureStudio(in: host)
            self.way = way
            isBusy = true
            progress = 0
            motion = DepthSlideMotion(width: Double(host.window?.bounds.width ?? host.bounds.width))
            compose(in: presenter.view, page: studio?.view ?? host)
            follow(share * CGFloat(motion.travel))
            guard let ending else { return }
            switch ending {
            case "land", "open": release(velocity: CGFloat(DepthSlideMotion.flick), forcedCancel: false)
            case "return", "cancel": release(velocity: -CGFloat(DepthSlideMotion.flick), forcedCancel: false)
            default: release(velocity: 0, forcedCancel: true)
            }
        }
    #endif
}

extension StudioReveal: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let host = gestureRecognizer.view, let presenter, !isBusy else { return false }
        if gestureRecognizer === entryPan {
            guard !isOpen, atRest(), presenter.presentedViewController == nil,
                StudioNavigationController.standing(in: presenter) == nil,
                Self.isTrailingEdge(touch.location(in: host), in: host)
            else { return false }
            return true
        }
        guard gestureRecognizer === exitPan, isOpen, let touched = touch.view else { return false }
        return !Self.keepsSwipeBack(touched, on: host)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let host = pan.view, !isBusy else { return false }
        let moved = pan.translation(in: host)
        let heading = moved == .zero ? pan.velocity(in: host) : moved
        guard abs(heading.x) > abs(heading.y) * 1.2 else { return false }
        let toward = Self.trailingToLeading(for: host)
        if pan === entryPan {
            return heading.x * toward > 0 && !isOpen && atRest()
        }
        return pan === exitPan && isOpen && heading.x * toward < 0
    }

    /// A drag inside the surface waits until a sideways drag has been ruled out.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === entryPan || gestureRecognizer === exitPan,
            let surface = gestureRecognizer.view
        else { return false }
        return other is UIPanGestureRecognizer && other.view?.isDescendant(of: surface) == true
    }

    /// Whether something under the finger on the Studio keeps a sideways drag for itself: a
    /// slider, a switch, a 3D model, or a strip that scrolls sideways and still has room.
    private static func keepsSwipeBack(_ view: UIView, on surface: UIView) -> Bool {
        let backward = -trailingToLeading(for: surface)
        var current: UIView? = view
        while let candidate = current, candidate !== surface {
            if candidate is UISlider || candidate is UISwitch || candidate is Model3DFrameView { return true }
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
