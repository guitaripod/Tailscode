import TailscodeCore
import UIKit

/// The device's own setup, on the page a computer is set up on: what it is and what it takes, a picture coming out of
/// its noise while the model comes, and the way to be rid of it again.
@MainActor
final class DeviceSetupViewController: UIViewController {
    /// Whether it stands in front of somebody, who then needs no notice of how it ended.
    static var isInView: Bool { shown?.viewIfLoaded?.window != nil }
    private static weak var shown: DeviceSetupViewController?

    private let page = FirstPictureView(frame: .zero)
    private let onPaint: @MainActor (String) -> Void
    private var desk: DeviceSetupDesk { .shared }

    /// - Parameter onPaint: has the device paint from now on, once the page is gone, and the words in the box at once
    ///   where there are any.
    init(onPaint: @escaping @MainActor (String) -> Void) {
        self.onPaint = onPaint
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func present(over presenter: UIViewController, onPaint: @escaping @MainActor (String) -> Void) {
        Theme.Haptics.tap()
        let nav = UINavigationController(rootViewController: DeviceSetupViewController(onPaint: onPaint))
        nav.sheetPresentationController?.detents = [.large()]
        nav.sheetPresentationController?.prefersGrabberVisible = true
        guard let studio = presenter as? StudioScreen else { return presenter.frontmostPresented.present(nav, animated: true) }
        studio.raise(nav)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        let bar = UINavigationBarAppearance()
        bar.configureWithTransparentBackground()
        navigationItem.standardAppearance = bar
        navigationItem.scrollEdgeAppearance = bar
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            customView: BetaBadge(feature: .deviceImages) { [weak self] in self?.reportLines ?? [] })
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        page.paintsFirst = false
        page.onAct = { [weak self] act in self?.take(act) }
        page.onStop = { [weak self] source in self?.confirmStop(from: source) }
        page.onExplain = { [weak self] in self.map { FeatureGuideViewController.present(.studio, from: $0) } }
        page.onAsk = { [weak self] ask in self?.keep(ask) }
        page.asked = FirstPictureAsk.standing(in: ImageStudio.shared.slot.promptDraft)
        page.pin(to: view)
        NotificationCenter.default.addObserver(
            self, selector: #selector(deskChanged), name: DeviceSetupDesk.changed, object: nil)
        read()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Self.shown = self
    }

    private var reportLines: [String] { ["device setup: \(desk.setup.stage), \(Int(desk.setup.fraction * 100))%"] }

    private var draft: String { ImageStudio.shared.slot.promptDraft.trimmed() }

    /// What waits in the box already is whatever its writer wanted, and ideas are only for a box that is empty.
    private var hasWords: Bool {
        page.asked == nil && !draft.isEmpty
    }

    @objc private func deskChanged() {
        let was = page.face?.phase
        read()
        guard viewIfLoaded?.window != nil, was == .working, page.face?.phase != .working else { return }
        (presentedViewController as? UIAlertController)?.dismiss(animated: true)
        switch page.face?.phase {
        case .ready: Theme.Haptics.success()
        case .trouble: Theme.Haptics.error()
        default: break
        }
    }

    private func read() {
        page.hidesStarters = hasWords
        page.show(desk.setup.face(price: FirstPicture.Reader.here().price, hasAsked: page.asked != nil || hasWords))
    }

    private func take(_ act: FirstPicture.Act) {
        switch act {
        case .setUp: begin()
        case .device: dismiss(animated: true) { [onPaint, draft] in onPaint(draft) }
        case .removeDevice: confirmRemoval()
        case .lookAgain, .addServer, .openServer, .cloud, .setUpDevice, .computer: break
        }
    }

    /// A download this large is asked about first where the network is paid for by the byte.
    private func begin() {
        guard DownloadCenter.shared.isCostly else { return desk.begin() }
        Task { [weak self] in
            guard await DownloadDesk.wantsOverCellular(DeviceImageGen.modelName, DeviceModelPack.size) else { return }
            self?.desk.begin()
        }
    }

    private func keep(_ ask: FirstPictureAsk?) {
        FirstPictureSteps.ask(ask)
        ImageStudio.shared.revise(brief: true) { $0.slot.promptDraft = ask?.words ?? "" }
    }

    private func confirmStop(from source: UIView) {
        ask(
            FirstPictureWords.stopTitle, FirstPictureWords.stopBody, FirstPictureWords.stop,
            otherwise: FirstPictureWords.goOn, from: source
        ) { [desk] in desk.stop() }
    }

    private func confirmRemoval() {
        ask(
            DeviceSetupWords.removeQuestion, DeviceSetupWords.removeNote, DeviceSetupWords.removeNow,
            otherwise: String(localized: "Cancel"), from: page
        ) { [desk] in desk.remove() }
    }

    private func ask(
        _ title: String, _ note: String, _ go: String, otherwise: String, from source: UIView,
        _ act: @escaping @MainActor () -> Void
    ) {
        let question = UIAlertController(title: title, message: note, preferredStyle: .alert)
        question.addAction(UIAlertAction(title: otherwise, style: .cancel))
        question.addAction(
            UIAlertAction(title: go, style: .destructive) { _ in
                Theme.Haptics.tap()
                act()
            })
        present(question, animated: true)
    }
}
