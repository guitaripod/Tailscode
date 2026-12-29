import UIKit

extension SettingsViewController {
    /// The split Settings stands in, while it holds the list and a page side by side. Folded to
    /// the single stack it is nil, and every screen is pushed as it always was.
    var splitSettings: SettingsSplitViewController? {
        guard page == .root, let split = splitViewController as? SettingsSplitViewController,
            !split.isCollapsed
        else { return nil }
        return split
    }

    /// Opens a screen from the first page: beside the list when there is one, and on top of it
    /// when there is not. The row that opened it stays lit so the list says where the person is.
    func show(_ screen: UIViewController, selecting item: Item? = nil, animated: Bool = true) {
        guard let split = splitSettings else {
            navigationController?.pushViewController(screen, animated: animated)
            return
        }
        sidebarSelection = item
        restoreSidebarSelection()
        split.showDetail(screen)
    }

    /// Whether choosing this row opens a screen beside the list, as against doing something.
    static func opensScreen(_ item: Item) -> Bool {
        switch item {
        case .page, .clean, .composerBar, .yourModel, .cloudPictures, .icons, .power, .guide, .haptics, .controller, .colosseum, .usage, .software, .softwareUpdate, .usageMeterTheme, .quotaUnit:
            return true
        default: return false
        }
    }

    /// Lights the row of the page showing, once the list has the row.
    func restoreSidebarSelection() {
        guard splitSettings != nil else { return }
        guard let item = sidebarSelection, let path = dataSource.indexPath(for: item) else {
            for path in collectionView.indexPathsForSelectedItems ?? [] {
                collectionView.deselectItem(at: path, animated: false)
            }
            return
        }
        guard collectionView.indexPathsForSelectedItems != [path] else { return }
        collectionView.selectItem(at: path, animated: false, scrollPosition: [])
    }

    /// The navigation controller a screen opened from anywhere in Settings is pushed on: the one
    /// beside the list when there is one.
    var deepestNavigation: UINavigationController? {
        splitSettings?.detailNavigation ?? navigationController
    }

    /// The first page of Settings inside whatever is presented over the board, in either shape.
    static func root(in presented: UIViewController?) -> SettingsViewController? {
        if let split = presented as? SettingsSplitViewController { return split.sidebar }
        return (presented as? UINavigationController)?.viewControllers.first as? SettingsViewController
    }

    /// The page the person is on, in either shape: the topmost one of the stack beside the list or
    /// of the single stack.
    static func onScreen(in presented: UIViewController?) -> SettingsViewController? {
        if let split = presented as? SettingsSplitViewController {
            return split.detailNavigation.topViewController as? SettingsViewController
        }
        return (presented as? UINavigationController)?.topViewController as? SettingsViewController
    }

    /// Back to the list: the page beside it is closed to its first screen, and in the single
    /// stack every page above the list is.
    func revealList() {
        navigationController?.popToRootViewController(animated: true)
        splitSettings?.detailNavigation.popToRootViewController(animated: true)
    }
}
