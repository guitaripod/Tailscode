import UIKit

extension UsageViewController {
    /// Hands Usage's two one-press verbs to the bar the system draws now: at the foot of a side
    /// bar, under the thumb, where a pull and the month card are otherwise a reach; nothing at all
    /// while the bar runs across the screen.
    func applyUsageSideBar() {
        guard isViewLoaded, let navigationController,
            navigationController.topViewController === self
        else { return }
        sideBar.read(traitCollection)
        let vertical = sideBar.isVertical
        let items = sideBar.toolbarItems()
        let wanted = items.isEmpty ? nil : items
        if toolbarItems != wanted { toolbarItems = wanted }
        let hidden = !vertical
        if navigationController.isToolbarHidden != hidden {
            navigationController.setToolbarHidden(hidden, animated: false)
        }
    }
}
