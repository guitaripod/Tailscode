import UIKit

/// Settings on a window wide enough for two columns: the first page stays on the left as the list
/// of pages and the page chosen stands beside it, the way the iPad's own Settings does, so a page
/// never replaces the list it was chosen from and a sheet as wide as the window is not one narrow
/// column in the middle of it. A window too narrow for both is the single stack
/// `SettingsNavigationController` is on its own, and a split that is squeezed to that folds back
/// into the list.
@MainActor
final class SettingsSplitViewController: UISplitViewController, UISplitViewControllerDelegate {
    static let preferredSize = CGSize(width: 1040, height: 780)
    static let narrowestWindow: CGFloat = 1000

    /// Whether a window of this width holds the list and a page side by side.
    static func fits(windowWidth: CGFloat, sizeClass: UIUserInterfaceSizeClass) -> Bool {
        sizeClass == .regular && windowWidth >= narrowestWindow
    }

    let sidebar: SettingsViewController
    private let sidebarNavigation: SettingsNavigationController
    private(set) var detailNavigation: SettingsNavigationController

    /// Called as the sheet takes the board's place and gives it back, which only the list's own
    /// navigation controller sees: a page chosen beside it is never what the sheet is covering.
    var onCover: ((Bool) -> Void)? {
        get { sidebarNavigation.onCover }
        set { sidebarNavigation.onCover = newValue }
    }

    init(sidebar: SettingsViewController, firstPage: SettingsViewController.Page) {
        self.sidebar = sidebar
        sidebarNavigation = SettingsNavigationController(rootViewController: sidebar)
        let first = SettingsViewController(page: firstPage == .root ? .connections : firstPage)
        first.navigationItem.largeTitleDisplayMode = .never
        detailNavigation = SettingsNavigationController(rootViewController: first)
        super.init(style: .doubleColumn)
        sidebar.sidebarSelection = .page(first.page)
        delegate = self
        preferredDisplayMode = .oneBesideSecondary
        preferredSplitBehavior = .tile
        presentsWithGesture = false
        displayModeButtonVisibility = .never
        minimumPrimaryColumnWidth = 320
        maximumPrimaryColumnWidth = 380
        preferredPrimaryColumnWidthFraction = 0.36
        setViewController(sidebarNavigation, for: .primary)
        setViewController(detailNavigation, for: .secondary)
        modalPresentationStyle = .formSheet
        preferredContentSize = Self.preferredSize
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Puts a screen in the column beside the list, where it is the first page of a stack of its
    /// own: what it opens is pushed there and Back returns to it, never to the list.
    func showDetail(_ screen: UIViewController) {
        screen.navigationItem.largeTitleDisplayMode = .never
        let next = SettingsNavigationController(rootViewController: screen)
        detailNavigation = next
        UIView.transition(
            with: view, duration: 0.18, options: [.transitionCrossDissolve, .allowAnimatedContent]
        ) {
            self.setViewController(next, for: .secondary)
        }
    }

    func splitViewController(
        _ svc: UISplitViewController,
        topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column
    ) -> UISplitViewController.Column {
        .primary
    }
}
