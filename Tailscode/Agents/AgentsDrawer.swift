import MidgarCore
import TailscodeCore
import UIKit

/// The Agents arena as Home's other drawer on a phone: the sidebar comes from the leading edge and
/// the arena from the trailing one, by a finger in from that edge or by any button that opens the
/// arena, and a swipe back toward the edge anywhere on it, its close button or Escape sends it away. It comes
/// over the whole window with `DepthSlide`, the motion the chat's terminal comes with, Home falling
/// back out of focus behind it, and Home is left in its window under it, live.
///
/// Only a window that holds the phone's one stack has it: where the window shows columns, or
/// something already stands over it, the arena covers the window instead.
@MainActor
final class AgentsDrawer: NSObject {
    private weak var home: HomeViewController?
    private weak var board: AgentsBoardNavigation?
    private lazy var slide = DepthSlide(route: self)

    init(home: HomeViewController) {
        self.home = home
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func install() {
        guard let view = home?.view else { return }
        slide.installEntry(on: view)
    }

    /// Whether a button's arena opens here rather than as a cover: the window holds one stack and
    /// nothing stands over it.
    var opensBoard: Bool {
        guard let workspace, !workspace.isShowingColumns, workspace.presentedViewController == nil,
            workspace.view.window != nil, !slide.isBusy
        else { return false }
        return true
    }

    /// Opens the arena as the drawer, as a button does.
    @discardableResult
    func open(animated: Bool = true) -> ArenaViewController? {
        guard opensBoard, let workspace else { return nil }
        let (navigation, board) = makeBoard()
        workspace.present(navigation, animated: animated)
        if !animated { slide.pageAppeared(navigation.view) }
        return board
    }

    private var workspace: WorkspaceSplitViewController? {
        home?.splitViewController as? WorkspaceSplitViewController
    }

    private func makeBoard() -> (AgentsBoardNavigation, ArenaViewController) {
        let board = ArenaViewController()
        let navigation = AgentsBoardNavigation(rootViewController: board)
        navigation.configureDrawer(self)
        self.board = navigation
        return (navigation, board)
    }

    /// Home at rest in front: the root of the window's one stack, nothing over it or on its way, the
    /// sidebar shut.
    private var homeAtRest: Bool {
        guard let home, let workspace, opensBoard, let stack = home.navigationController,
            stack.viewControllers.first === home, stack.topViewController === home, stack.transitionCoordinator == nil,
            home.view.window != nil, home.presentedViewController == nil,
            home.phoneSidebar?.sidebar.headsOpen != true,
            workspace.view.window?.windowScene?.activationState == .foregroundActive
        else { return false }
        return true
    }

    #if DEBUG
        /// `TAILSCODE_AGENTS_DRAWER` drives the drawer without a finger once Home stands: `0.5` holds
        /// it paused at that share, `land@0.5` or `return@0.5` carries it to an end, and `open` opens
        /// it by its button; `TAILSCODE_AGENTS_DRAWER_BACK` does the same for the way back two seconds
        /// after it has landed, `done` as the close button does.
        func stageIfAsked() {
            let environment = ProcessInfo.processInfo.environment
            guard let spec = environment["TAILSCODE_AGENTS_DRAWER"] else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Double(environment["TAILSCODE_AGENTS_DRAWER_WAIT"] ?? "") ?? 2.5))
                guard let self else { return }
                if spec == "open" {
                    self.open()
                } else {
                    let (ending, share) = Self.staging(spec)
                    self.slide.stage(.cover, at: share, ending: ending)
                    MidgarLog.info("agents drawer staged at \(share) ending=\(ending ?? "hold")", category: .ui)
                    guard ending == "land" || ending == "open" else { return }
                }
                guard let back = environment["TAILSCODE_AGENTS_DRAWER_BACK"] else { return }
                try? await Task.sleep(for: .seconds(2))
                if back == "done" {
                    self.board?.dismiss(animated: true)
                    return
                }
                let (ending, share) = Self.staging(back)
                self.slide.stage(.uncover, at: share, ending: ending)
                MidgarLog.info("agents drawer back staged at \(share) ending=\(ending ?? "hold")", category: .ui)
            }
        }

        private static func staging(_ spec: String) -> (ending: String?, share: CGFloat) {
            let pieces = spec.split(separator: "@", maxSplits: 1).map(String.init)
            let ending = pieces.count == 2 ? pieces[0] : nil
            return (ending, CGFloat(Double(pieces.last ?? "") ?? 0.5))
        }
    #endif
}

extension AgentsDrawer: DepthSlideRoute {
    var slideName: String { "agents" }

    func slideMayCover(_ slide: DepthSlide) -> Bool { homeAtRest }

    func slideCover(_ slide: DepthSlide, byFinger: Bool) -> Bool {
        guard let workspace else { return false }
        let (navigation, _) = makeBoard()
        workspace.present(navigation, animated: true)
        return true
    }

    func slideMayUncover(_ slide: DepthSlide) -> Bool {
        guard let board, board.presentingViewController != nil, board.presentedViewController == nil,
            !board.isBeingPresented, !board.isBeingDismissed, board.view.window != nil
        else { return false }
        return true
    }

    func slideUncover(_ slide: DepthSlide) {
        board?.dismiss(animated: true)
    }

    func slideGround(_ slide: DepthSlide) -> UIView? {
        workspace?.view
    }

    func slidePageColor(_ slide: DepthSlide) -> UIColor {
        WallPalette.current(theme: ThemeSelection.theme).deep.color()
    }

    func slide(_ slide: DepthSlide, restedOnPage onPage: Bool) {
        guard onPage, let board else { return }
        slide.pageAppeared(board.view)
    }

    /// The message box keeps its own sideways swipe, which walks its lanes, even at the edge.
    func slide(_ slide: DepthSlide, keepsEdgeTouchOn view: UIView) -> Bool {
        guard let bar = home?.composerBar else { return false }
        return view.isDescendant(of: bar)
    }
}

extension AgentsDrawer: UIViewControllerTransitioningDelegate {
    func animationController(
        forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        presented === board ? slide.animation(for: .cover) : nil
    }

    func animationController(
        forDismissed dismissed: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        dismissed === board ? slide.animation(for: .uncover) : nil
    }

    func interactionControllerForPresentation(
        using animator: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        slide.interaction(for: animator)
    }

    func interactionControllerForDismissal(
        using animator: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        slide.interaction(for: animator)
    }
}
