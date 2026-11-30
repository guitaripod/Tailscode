import UIKit

/// What the terminal keeps under the thumb while the system draws its bars down a side edge: the
/// pasteboard, which is how a command arrives from another app, and the way out of typing, which a
/// phone's keyboard has no key for. Neither opens a menu. Without a vertical bar the bar holds
/// nothing: the key row above the keyboard already carries both.
@MainActor
final class TerminalSideBar {
    struct Actions {
        let paste: @MainActor () -> Void
        let hideKeyboard: @MainActor () -> Void
    }

    private(set) var isVertical = false

    private let paste: UIBarButtonItem
    private let hideKeyboard: UIBarButtonItem

    init(actions: Actions) {
        paste = UIBarButtonItem(
            title: String(localized: "Paste"),
            image: UIImage(systemName: "doc.on.clipboard"),
            primaryAction: UIAction { _ in actions.paste() })
        hideKeyboard = UIBarButtonItem(
            title: String(localized: "Hide keyboard"),
            image: UIImage(systemName: "keyboard.chevron.compact.down"),
            primaryAction: UIAction { _ in actions.hideKeyboard() })
        VerticalBar.rank(paste, .keep)
        VerticalBar.rank(hideKeyboard, .standard)
    }

    /// Takes in the traits the screen now has and says whether its bar changed axis.
    func read(_ traits: UITraitCollection) -> Bool {
        let vertical = VerticalBar.isPresent(in: traits)
        guard vertical != isVertical else { return false }
        isVertical = vertical
        return true
    }

    func toolbarItems() -> [UIBarButtonItem] {
        guard isVertical else { return [] }
        return [paste, hideKeyboard]
    }
}

extension TerminalViewController {
    /// Hands the shell's two reachable verbs to the bar the system draws now: at the foot of a
    /// side bar, under the thumb, where the key row is out of reach with the keyboard away.
    func applyTerminalSideBar() {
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
