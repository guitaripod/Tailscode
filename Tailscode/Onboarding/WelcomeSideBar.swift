import UIKit

/// What the welcome keeps under the thumb while the system draws its bars down a side edge: the
/// three ways into the app, the demo first, so a newcomer's first press does not need a reach to
/// the middle of a wide screen. Without a vertical bar the same ways in are in the page and the
/// bar holds nothing, because a toolbar on that layout would be a strip the page already carries.
@MainActor
final class WelcomeSideBar {
    struct Actions {
        let demo: @MainActor () -> Void
        let connect: @MainActor () -> Void
        let setUp: @MainActor () -> Void
    }

    private(set) var isVertical = false

    private let demo: UIBarButtonItem
    private let connect: UIBarButtonItem
    private let setUp: UIBarButtonItem

    init(actions: Actions) {
        demo = UIBarButtonItem(
            title: String(localized: "Try the demo"),
            image: UIImage(systemName: "sparkles"),
            primaryAction: UIAction { _ in actions.demo() })
        connect = UIBarButtonItem(
            title: String(localized: "Code or link"),
            image: UIImage(systemName: "link"),
            primaryAction: UIAction { _ in actions.connect() })
        setUp = UIBarButtonItem(
            title: String(localized: "Set up"),
            image: UIImage(systemName: "desktopcomputer"),
            primaryAction: UIAction { _ in actions.setUp() })
        VerticalBar.rank(demo, .keep)
        VerticalBar.rank(connect, .standard)
        VerticalBar.rank(setUp, .standard)
    }

    /// Takes in the traits the screen now has and says whether its bar changed axis.
    func read(_ traits: UITraitCollection) -> Bool {
        let vertical = VerticalBar.isPresent(in: traits)
        guard vertical != isVertical else { return false }
        isVertical = vertical
        return true
    }

    /// The foot of the bar: the demo, the code a machine printed, and setting a machine up.
    func toolbarItems() -> [UIBarButtonItem] {
        guard isVertical else { return [] }
        return [demo, connect, setUp]
    }
}
