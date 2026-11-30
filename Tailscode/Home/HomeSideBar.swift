import UIKit

/// What Home keeps under the thumb while the system draws its bars down a side edge: the rooms a
/// person leaves Home for — the whole chat list, Usage and Settings — so each is one press from
/// the foot instead of a reach to the top of a tall bar or two levels into the tools menu. The
/// composer on the page is the new chat and the orb above says what the agents are doing, so the
/// foot repeats neither. Without a vertical bar the bar holds nothing and the gear and the tools
/// menu carry the same doors where they always have.
@MainActor
final class HomeSideBar {
    struct Actions {
        let chats: @MainActor () -> Void
        let usage: @MainActor () -> Void
        let settings: @MainActor () -> Void
    }

    private(set) var isVertical = false

    private let chats: UIBarButtonItem
    private let usage: UIBarButtonItem
    private let settings: UIBarButtonItem

    init(actions: Actions) {
        chats = UIBarButtonItem(
            title: String(localized: "Chats"),
            image: UIImage(systemName: "bubble.left.and.bubble.right"),
            primaryAction: UIAction { _ in actions.chats() })
        usage = UIBarButtonItem(
            title: String(localized: "Usage"),
            image: UIImage(systemName: "chart.bar"),
            primaryAction: UIAction { _ in actions.usage() })
        settings = UIBarButtonItem(
            title: String(localized: "Settings"),
            image: UIImage(systemName: "gearshape"),
            primaryAction: UIAction { _ in actions.settings() })
        VerticalBar.rank(chats, .keep)
        VerticalBar.rank(usage, .standard)
        VerticalBar.rank(settings, .keep)
    }

    /// Takes in the traits the screen now has and says whether its bar changed axis.
    func read(_ traits: UITraitCollection) -> Bool {
        let vertical = VerticalBar.isPresent(in: traits)
        guard vertical != isVertical else { return false }
        isVertical = vertical
        return true
    }

    /// The foot of the bar, in the order a person leaves Home: the list first, then what the list
    /// cannot show, then everything else.
    func toolbarItems() -> [UIBarButtonItem] {
        guard isVertical else { return [] }
        return [chats, usage, settings]
    }
}
