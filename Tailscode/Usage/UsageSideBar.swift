import UIKit

/// What Usage keeps under the thumb while the system draws its bars down a side edge: asking every
/// bridge again, and the month's full ledger, which otherwise waits at the end of a long scroll.
/// Both are one press and neither opens a menu. Without a vertical bar the bar holds nothing and
/// the same two are the pull on the ledger and the month card.
@MainActor
final class UsageSideBar {
    struct Actions {
        let refresh: @MainActor () -> Void
        let analytics: @MainActor () -> Void
    }

    private(set) var isVertical = false

    private let refresh: UIBarButtonItem
    private let analytics: UIBarButtonItem

    init(actions: Actions) {
        refresh = UIBarButtonItem(
            title: String(localized: "Refresh"),
            image: UIImage(systemName: "arrow.clockwise"),
            primaryAction: UIAction { _ in actions.refresh() })
        analytics = UIBarButtonItem(
            title: String(localized: "Analytics"),
            image: UIImage(systemName: "chart.pie"),
            primaryAction: UIAction { _ in actions.analytics() })
        VerticalBar.rank(refresh, .keep)
        VerticalBar.rank(analytics, .standard)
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
        return [refresh, analytics]
    }
}
