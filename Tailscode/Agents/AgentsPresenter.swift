import UIKit

/// Where the board opens from: any screen, over whatever is on top of its window, and closed again
/// by the same road. In a window that holds the phone's one stack with nothing over it, it is
/// Home's trailing drawer (`AgentsDrawer`), whose swipe back closes it; anywhere else it is a sheet
/// like Settings and the other panels, so a swipe down closes it as it closes them. The peek rises
/// over it as a sheet either way.
@MainActor
enum AgentsPresenter {
    /// The board's mark wherever a button opens it.
    static let symbol = "person.2"

    @discardableResult
    static func present(from presenter: UIViewController, animated: Bool = true)
        -> AgentsBoardViewController?
    {
        let chain = presented(from: presenter)
        guard board(in: chain) == nil, let top = chain.last, !top.isBeingDismissed else { return nil }
        if let drawer = drawer(for: presenter), drawer.opensBoard {
            Theme.Haptics.tap()
            return drawer.open(animated: animated)
        }
        let board = AgentsBoardViewController()
        let navigation = AgentsBoardNavigation(rootViewController: board)
        navigation.configureBoardSheet()
        Theme.Haptics.tap()
        top.present(navigation, animated: animated)
        return board
    }

    /// The wall, full screen over whatever is on top of the window: what Home's orb opens. A wall
    /// already up is left as it is.
    static func presentWall(from presenter: UIViewController) {
        let chain = presented(from: presenter)
        guard !chain.contains(where: { $0 is WatchViewController }), let top = chain.last,
            !top.isBeingDismissed
        else { return }
        Theme.Haptics.tap()
        top.present(WatchViewController(), animated: true)
    }

    static func toggle(from presenter: UIViewController) {
        if let shown = board(in: presented(from: presenter)) {
            shown.dismiss(animated: true)
        } else {
            present(from: presenter)
        }
    }

    /// The drawer of the window `presenter` stands in, which is Home's.
    private static func drawer(for presenter: UIViewController) -> AgentsDrawer? {
        (presenter.view.window?.rootViewController as? WorkspaceSplitViewController)?.home.agentsDrawer
    }

    private static func presented(from presenter: UIViewController) -> [UIViewController] {
        var chain = [presenter.view.window?.rootViewController ?? presenter]
        while let next = chain.last?.presentedViewController { chain.append(next) }
        return chain
    }

    /// Posted with the window scene the board covers as its object and `covered` in its user info,
    /// as the board's sheet rises and as it starts to leave.
    static let boardCoverDidChange = Notification.Name("tailscode.agents.boardCover")

    private static func board(in chain: [UIViewController]) -> UIViewController? {
        chain.first { ($0 as? UINavigationController)?.viewControllers.first is AgentsBoardViewController }
    }
}

/// The board's sheet or drawer, which says when it covers the window it rose over, so what is drawn
/// under it can rest the way it rests under Settings. A wall opened over the board leaves it
/// covering.
@MainActor
final class AgentsBoardNavigation: UINavigationController {
    /// The drawer this came in as, held for as long as it stands: a presentation holds its
    /// transitioning delegate weakly.
    private var drawer: AgentsDrawer?

    /// A form sheet is centred in whatever window presents it and leaves every edge clear, so a
    /// board opened on one display and unfolded onto another can never hang off the bottom of the
    /// new one; on a compact iPhone the system draws the same form as its full-height sheet.
    func configureBoardSheet() {
        modalPresentationStyle = .formSheet
        if let sheet = sheetPresentationController {
            sheet.prefersGrabberVisible = true
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.largestUndimmedDetentIdentifier = nil
        }
    }

    /// Over the whole window, which it covers, with Home left live in its window under it; the
    /// slide in and out is the drawer's, and it speaks for the status bar while it stands.
    func configureDrawer(_ drawer: AgentsDrawer) {
        self.drawer = drawer
        modalPresentationStyle = .overFullScreen
        modalPresentationCapturesStatusBarAppearance = true
        transitioningDelegate = drawer
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if drawer != nil { view.accessibilityViewIsModal = true }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        post(covered: true)
    }

    /// Leaving covers both ends: dismissed, or a drawer pulled part way in and let go of before it
    /// landed.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isBeingDismissed || isBeingPresented else { return }
        post(covered: false)
    }

    /// VoiceOver's escape, which a sheet answers by itself and a drawer has to.
    override func accessibilityPerformEscape() -> Bool {
        guard drawer != nil, presentedViewController == nil else { return false }
        dismiss(animated: true)
        return true
    }

    private func post(covered: Bool) {
        guard let scene = presentingViewController?.view.window?.windowScene else { return }
        NotificationCenter.default.post(
            name: AgentsPresenter.boardCoverDidChange, object: scene, userInfo: ["covered": covered])
    }
}
