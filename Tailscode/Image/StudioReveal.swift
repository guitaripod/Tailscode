import TailscodeCore
import UIKit

/// The way between Home and the Studio, which lies just off Home's trailing edge: a finger in from there
/// (the right edge in a left-to-right language) slides it over Home, which falls back out of focus behind
/// it, and a swipe the other way on the Studio, or its Done button, slides it back off. The motion and the
/// feel are `DepthSlide`'s; this puts the Studio up over Home and takes it down again.
///
/// Home stays in the window under it and holds still (`setUnderStudio`), so the way back has a screen to
/// show from its first frame.
@MainActor
final class StudioReveal: NSObject {
    private weak var home: HomeViewController?
    private weak var studio: StudioNavigationController?
    private var spare: StudioNavigationController?
    private var spareLife: Task<Void, Never>?
    private var lane: StudioLaneKind?
    /// The picture Home is under while the Studio is on its way up.
    private weak var cover: UIView?
    private var then: (() -> Void)?
    private lazy var slide = DepthSlide(route: self)

    /// How long a Studio made ready for a finger that never slid is kept for the next one.
    private static let spareKeeps = Duration.seconds(8)

    init(home: HomeViewController) {
        self.home = home
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Whether the Studio is between two places, when nothing on Home is seen to move.
    var isMoving: Bool { slide.isBusy }

    func install() {
        guard let home else { return }
        slide.listenForEntry(on: home.view)
    }

    /// Opens the Studio on a lane by its spring alone; false when Home is not alone in front.
    func open(_ lane: StudioLaneKind, then: (() -> Void)? = nil) -> Bool {
        guard mayCover else { return false }
        self.lane = lane
        self.then = then
        defer { self.lane = nil }
        return slide.play(.cover)
    }

    /// The Studio for a way in the slide does not have, such as over an open sidebar: it rises like any
    /// screen, and leaves like this one.
    func risen(on lane: StudioLaneKind, in window: UIWindow) -> StudioNavigationController {
        let screen = ready(lane, in: window)
        dropSpare()
        studio = screen
        slide.listenForExit(on: screen.view)
        return screen
    }

    /// Slides the Studio back off, for its own way out; false when it is not this one's to take.
    func close(_ screen: StudioNavigationController) -> Bool {
        guard screen === studio, mayUncover else { return false }
        return slide.play(.uncover)
    }

    /// The Studio went some other way than a slide: put away with everything else over Home.
    func studioLeaves(_ screen: StudioNavigationController) {
        guard screen === studio, !slide.isBusy else { return }
        home?.setUnderStudio(false)
    }

    /// The Studio stands over Home, however it came.
    func studioStands(_ screen: StudioNavigationController) {
        guard screen === studio, !slide.isBusy else { return }
        home?.setUnderStudio(true)
    }

    private var mayCover: Bool {
        guard let home else { return false }
        return !slide.isBusy && home.isHomeAtRest && StudioNavigationController.standing(in: home) == nil
    }

    private var mayUncover: Bool {
        guard let studio else { return false }
        return !slide.isBusy && studio.presentingViewController != nil && studio.presentedViewController == nil
            && !studio.isBeingDismissed && studio.view.window != nil
    }

    /// The Studio on the lane asked for, already laid out at the size it will have.
    private func ready(_ lane: StudioLaneKind, in window: UIWindow) -> StudioNavigationController {
        if let spare, spare.lane == lane, spare.view.bounds.size == window.bounds.size { return spare }
        let screen = StudioNavigationController(lane: lane)
        screen.modalPresentationStyle = .overFullScreen
        screen.modalPresentationCapturesStatusBarAppearance = true
        screen.reveal = self
        screen.view.frame = window.bounds
        screen.view.layoutIfNeeded()
        return screen
    }

    private func dropSpare() {
        spareLife?.cancel()
        spareLife = nil
        spare = nil
    }

    #if DEBUG
        /// Drives the slide without a finger so a staged launch can photograph and check it.
        /// `progress` holds it at that share; `open` or `cancel` carries it to an end.
        func stageOpen(at progress: CGFloat, ending: String? = nil) {
            slide.stage(.cover, at: progress, ending: ending)
        }

        /// The same for the way back from the Studio to Home.
        func stageClose(at progress: CGFloat, ending: String? = nil) {
            slide.stage(.uncover, at: progress, ending: ending)
        }
    #endif
}

extension StudioReveal: DepthSlideRoute {
    var slideName: String { "studio" }

    func slideMayCover(_ slide: DepthSlide) -> Bool { mayCover }

    /// The Studio is made while the finger is still deciding, so it is there when the slide begins.
    func slideMayBegin(_ slide: DepthSlide) {
        guard let window = home?.view.window else { return }
        spare = ready(StudioDoorLight.now.lane, in: window)
        spareLife?.cancel()
        spareLife = Task { [weak self] in
            try? await Task.sleep(for: Self.spareKeeps)
            guard !Task.isCancelled else { return }
            self?.dropSpare()
        }
    }

    /// The Studio is not seen until the slide has it: UIKit puts it up a moment after it is asked, at its
    /// place over Home. Until then Home is under its own picture, since UIKit takes a keyboard away at once and
    /// Home would be seen to settle.
    func slideCover(_ slide: DepthSlide, byFinger: Bool, stands: @escaping (DepthSlideScene?) -> Void) {
        guard let home, let window = home.view.window, let root = window.rootViewController else { return stands(nil) }
        let screen = ready(lane ?? StudioDoorLight.now.lane, in: window)
        dropSpare()
        let ground = DepthSlideStage.picture(of: root.view, drawnAlready: true)
        studio = screen
        slide.listenForExit(on: screen.view)
        home.setUnderStudio(true)
        if byFinger { StudioEdgeGlint.found() }
        screen.view.alpha = 0
        if let ground { root.view.addSubview(ground) }
        cover = ground
        root.present(screen, animated: false) { [weak home] in
            stands(.live(screen.view, over: ground, color: screen.view.backgroundColor ?? Theme.Color.background))
            CATransaction.flush()
            home?.view.endEditing(true)
        }
    }

    func slideMayUncover(_ slide: DepthSlide) -> Bool { mayUncover }

    func slideUncover(_ slide: DepthSlide, stands: @escaping (DepthSlideScene?) -> Void) {
        guard let studio, let root = studio.presentingViewController else { return stands(nil) }
        studio.view.endEditing(true)
        stands(
            .live(
                studio.view, over: DepthSlideStage.picture(of: root.view, drawnAlready: true),
                color: studio.view.backgroundColor ?? Theme.Color.background))
    }

    /// Home catches up with what it missed while the page is still sliding off it, and is pictured again
    /// as it is then, so nothing on it changes as it lands.
    func slide(_ slide: DepthSlide, headsForPage toPage: Bool) {
        guard let home else { return }
        let missed = home.isUnderStudio && !toPage
        home.setUnderStudio(toPage)
        guard missed, slide.way == .uncover, let root = studio?.presentingViewController?.view,
            let picture = DepthSlideStage.picture(of: root, drawnAlready: false)
        else { return }
        slide.refreshGround(picture)
    }

    func slide(_ slide: DepthSlide, _ way: DepthSlide.Way, restedOnPage onPage: Bool) {
        let then = then
        self.then = nil
        if !onPage { cover?.removeFromSuperview() }
        guard !onPage else {
            then?()
            return
        }
        studio?.presentingViewController?.dismiss(animated: false)
        studio = nil
        home?.setUnderStudio(false)
        home?.hearStudio()
    }

    /// The message box keeps its own sideways swipe, which walks its lanes, even at the edge.
    func slide(_ slide: DepthSlide, keepsEdgeTouchOn view: UIView) -> Bool {
        home.map { view.isDescendant(of: $0.composerBar) } ?? false
    }
}
