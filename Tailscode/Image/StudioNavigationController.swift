import TailscodeCore
import UIKit

/// The Studio: one screen over the work with two lanes, pictures and clips, that come off the same card
/// and start from each other.
///
/// Each lane keeps its own stage, shelf and words for as long as the Studio is up, so going to the other
/// one and back finds everything where it was. It stands over whatever was on screen and closes back to
/// it. Nothing that renders is its own: closing it stops nothing.
///
/// It also has the last word on Escape while something stands over it. A key nobody takes ends up with
/// whoever presented first, which is Home, and Home puts everything away at once, the Studio with the
/// sheet. Here one press is one step: out of the words being typed, back a page, and then away with the
/// topmost thing alone.
@MainActor
final class StudioNavigationController: UINavigationController {
    private(set) var lane: StudioLaneKind
    /// The slide that lies between it and Home, where it stands over Home.
    weak var reveal: StudioReveal?
    private var screens: [StudioLaneKind: StudioScreen] = [:]

    private static let crossing: TimeInterval = 0.22

    init(lane: StudioLaneKind = StudioLaneMemory.lane()) {
        self.lane = StudioLaneKind.making.contains(lane) ? lane : .image
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        viewControllers = [screen(for: self.lane)]
        StudioLaneMemory.remember(self.lane)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The Studio that is up in this window, whatever stands over it by now.
    static func standing(in presenter: UIViewController) -> StudioNavigationController? {
        var screen = presenter.viewIfLoaded?.window?.rootViewController
        while let shown = screen {
            if let studio = shown as? StudioNavigationController, !studio.isBeingDismissed { return studio }
            screen = shown.presentedViewController
        }
        return nil
    }

    /// Brings the Studio up on a lane over whatever `presenter` shows by now, or back to the front where
    /// it is up already.
    @discardableResult
    static func open(_ lane: StudioLaneKind, over presenter: UIViewController) -> StudioNavigationController {
        if let studio = standing(in: presenter) {
            studio.comeForward(lane)
            return studio
        }
        let studio = StudioNavigationController(lane: lane)
        presenter.frontmostPresented.present(studio, animated: true)
        return studio
    }

    /// Closes the Studio, the way it came where it slid in.
    func leave() {
        if reveal?.close(self) != true { dismiss(animated: true) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        reveal?.studioStands(self)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed { reveal?.studioLeaves(self) }
    }

    /// Puts away what stands over the Studio and shows a lane of it.
    func comeForward(_ lane: StudioLaneKind) {
        if let cover = presentedViewController, !cover.isBeingDismissed { dismiss(animated: true) }
        show(lane)
    }

    /// Goes to a lane. The words being written are put down first, in the lane they belong to.
    func show(_ next: StudioLaneKind) {
        guard next != lane, StudioLaneKind.making.contains(next) else { return }
        viewIfLoaded?.endEditing(true)
        lane = next
        StudioLaneMemory.remember(next)
        let screen = screen(for: next)
        guard let view = viewIfLoaded, view.window != nil else {
            setViewControllers([screen], animated: false)
            return
        }
        UIView.transition(
            with: view, duration: Self.crossing, options: [.transitionCrossDissolve, .allowUserInteraction]
        ) {
            self.setViewControllers([screen], animated: false)
            view.layoutIfNeeded()
        }
    }

    /// Takes in a picture and goes to the lane it is for: held for the next one to be painted from, or as
    /// what the next clip opens on. That lane's stage lets go of whatever it was showing.
    func take(_ parcel: StudioParcel) {
        switch parcel.lane {
        case .image: ImageStudio.shared.bring(ImageGenReference(path: parcel.path))
        case .video, .device: open(ForgeOpening(frame: .file(parcel.path)))
        }
        show(parcel.lane)
    }

    /// Opens the next clip on a picture, on a stage that has let go of the clip it was playing.
    func open(_ opening: ForgeOpening) {
        (screens[.video] as? VideoForgeViewController)?.releaseStage()
        ForgeRunner.shared.open(opening)
        show(.video)
    }

    private func screen(for lane: StudioLaneKind) -> StudioScreen {
        if let kept = screens[lane] { return kept }
        let made: StudioScreen = lane == .video ? VideoForgeViewController() : ImageStudioViewController()
        screens[lane] = made
        return made
    }

    override var keyCommands: [UIKeyCommand]? {
        guard presentedViewController != nil else { return nil }
        let step = UIKeyCommand(
            title: ImageGenSurface.dismissTitle, action: #selector(stepOut), input: UIKeyCommand.inputEscape)
        step.wantsPriorityOverSystemBehavior = true
        return [step]
    }

    @objc private func stepOut() {
        var top = presentedViewController
        while let over = top?.presentedViewController { top = over }
        guard let top, !top.isBeingDismissed else { return }
        if !(top is UIAlertController), top.view.endEditing(true) { return }
        if let pages = top as? UINavigationController, pages.viewControllers.count > 1 {
            pages.popViewController(animated: true)
        } else if !top.isModalInPresentation {
            top.dismiss(animated: true)
        }
    }
}

/// The switch between the Studio's lanes, in the middle of its bar.
@MainActor
final class StudioLaneSwitch: UISegmentedControl {
    var onPick: ((StudioLaneKind) -> Void)?
    private var lane = StudioLaneKind.image

    init() {
        super.init(items: StudioLaneKind.making.map(\.title))
        addAction(
            UIAction { [weak self] _ in self?.picked() }, for: .valueChanged)
        accessibilityLabel = StudioEntryPoint.title
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func stand(on lane: StudioLaneKind) {
        self.lane = lane
        selectedSegmentIndex = StudioLaneKind.making.firstIndex(of: lane) ?? 0
    }

    /// Both lanes stay up, each with its own switch: this one is set back to the lane it belongs to, for
    /// when somebody returns to it.
    private func picked() {
        guard StudioLaneKind.making.indices.contains(selectedSegmentIndex) else { return }
        let wanted = StudioLaneKind.making[selectedSegmentIndex]
        guard wanted != lane else { return }
        Theme.Haptics.selection()
        onPick?(wanted)
        stand(on: lane)
    }
}
