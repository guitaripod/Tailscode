import TailscodeCore
import UIKit

/// What a screen says about itself to a pad. One that says nothing is a page whose things are pressed and
/// scrolled, with a way back; everything more is a screen's own.
@MainActor
protocol PadHost: UIViewController {
    var padContext: PadContext { get }
    /// The actions that would do something now, beside those every screen has.
    var padCan: Set<PadAction> { get }
    func padRun(_ action: PadAction) -> Bool
    /// The two halves of something that lasts for as long as its button is down.
    func padBegin(_ action: PadAction)
    func padEnd(_ action: PadAction, _ ending: PadEnding)
    /// Where the ring begins.
    var padHome: UIView? { get }
    /// What stands at the foot of the screen, which the hints stand on.
    var padFloor: UIView? { get }
    /// The box holding words that have not been sent, while it holds any.
    var padDraft: UIView? { get }
    /// Whether the cross is the screen's own here, as in a terminal.
    func padSteer(_ way: PadDirection) -> Bool
    /// A stick is about to scroll one of its pages that way.
    func padWillScroll(_ page: UIScrollView, up: Bool)
}

extension PadHost {
    func padBegin(_ action: PadAction) {}
    func padEnd(_ action: PadAction, _ ending: PadEnding) {}
    var padHome: UIView? { nil }
    var padFloor: UIView? { nil }
    var padDraft: UIView? { nil }
    func padSteer(_ way: PadDirection) -> Bool { false }
    func padWillScroll(_ page: UIScrollView, up: Bool) {}
}

/// Something in a page that an agent waits for an answer on. The ring goes there by itself while the hand
/// rests, and the button that denies answers it.
@MainActor
protocol PadAsking: UIView {
    func padDeny()
}

/// What a pad does wherever the person is, which the window answers.
@MainActor
protocol PadApp: AnyObject {
    var padCan: Set<PadAction> { get }
    func padRun(_ action: PadAction) -> Bool
    /// What has been drawn over the page and is all there is to press while it is, such as the side bar.
    var padCover: UIView? { get }
}

/// The screens of a window a person can see, and where one thing is among them.
@MainActor
enum PadScreens {
    /// The screens inside a container, the first the one furthest to the left.
    static func leaves(of controller: UIViewController?) -> [UIViewController] {
        switch controller {
        case nil: return []
        case let stack as UINavigationController: return stack.topViewController.map(leaves) ?? [stack]
        case let tabs as UITabBarController: return tabs.selectedViewController.map(leaves) ?? [tabs]
        case let split as UISplitViewController:
            let columns: [UISplitViewController.Column] = split.isCollapsed ? [.compact, .secondary] : [.primary, .supplementary, .secondary]
            let shown = columns.compactMap(split.viewController(for:)).filter { isInSight($0.viewIfLoaded) }
            return split.isCollapsed ? leaves(of: shown.first) : shown.flatMap(leaves)
        case let page?: return [page]
        }
    }

    static func leaf(of view: UIView, among leaves: [UIViewController]) -> UIViewController? {
        leaves.first { $0.viewIfLoaded.map(view.isDescendant(of:)) ?? false }
            ?? leaves.first { $0.navigationController?.viewIfLoaded.map(view.isDescendant(of:)) ?? false }
    }

    private static func isInSight(_ view: UIView?) -> Bool {
        guard let view, let window = view.window, !view.isHidden else { return false }
        let shown = view.convert(view.bounds, to: window).intersection(window.bounds)
        return !shown.isNull && shown.width > 60
    }
}
