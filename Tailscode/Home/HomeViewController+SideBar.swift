import UIKit

extension HomeViewController {
    /// Hands Home's rooms to the bar the system draws now: at the foot of a side bar, under the
    /// thumb, where the chat list, Usage and Settings are one press away; nothing at all while the
    /// bar runs across the screen, where the gear and the tools menu already hold them.
    func applyHomeSideBar() {
        guard isViewLoaded, let navigationController,
            navigationController.topViewController === self
        else { return }
        let changed = sideBar.read(traitCollection)
        let vertical = sideBar.isVertical
        settingsBarItem.isHidden = vertical
        let items = sideBar.toolbarItems()
        let wanted = items.isEmpty ? nil : items
        if toolbarItems != wanted { toolbarItems = wanted }
        let hidden = !vertical
        if navigationController.isToolbarHidden != hidden {
            navigationController.setToolbarHidden(hidden, animated: false)
        }
        if changed { updateLeftBarItems() }
    }
}
