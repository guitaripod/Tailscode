import TailscodeCore
import UIKit

/// Presses what a pad stands on the way a finger would: through the control's own actions and the list's own
/// delegate, so whatever asks before it lets something through asks a pad as well.
@MainActor
enum PadPresser {
    /// What came of a press.
    enum Outcome {
        case done
        /// It has a menu, which is shown where it is.
        case menu(UIMenu)
        case nothing
    }

    static func press(_ thing: PadThing, in sight: PadSight) -> Outcome {
        switch thing.kind {
        case .control(let control): return press(control, in: sight)
        case .cell(let list, let path): return choose(path, in: list)
        case .row(let table, let path):
            table.selectRow(at: path, animated: false, scrollPosition: .none)
            table.delegate?.tableView?(table, didSelectRowAt: path)
        case .press(let gesture): gesture.press()
        case .text(let text): text.becomeFirstResponder()
        case .alert(let label, _): return activate(label) ? .done : .nothing
        case .piece(_, let piece): piece.press()
        }
        return .done
    }

    /// The menu a long press or a right-click opens there, and nothing where there is none.
    static func menu(of thing: PadThing) -> UIMenu? {
        switch thing.kind {
        case .cell(let list, let path): return menu(of: list, at: path)?.padMenu ?? menu(over: thing.view, around: thing)
        case .control(let button as UIButton) where button.menu != nil: return button.menu
        default: return menu(over: thing.view, around: thing)
        }
    }

    static func hasMenu(_ thing: PadThing) -> Bool {
        switch thing.kind {
        case .cell(let list, let path): return hasMenu(list, at: path, named: thing.name) || interaction(over: thing.view) != nil
        case .control(let button as UIButton) where button.menu != nil: return true
        default: return interaction(over: thing.view) != nil
        }
    }

    private static var isOnlyAsking = false
    private static var known: [PadName: (has: Bool, until: TimeInterval)] = [:]

    /// Whether a list has a menu for this row. A list says so only by making one, so what it said is good for a
    /// while.
    static func hasMenu(_ list: UICollectionView, at path: IndexPath, named name: PadName) -> Bool {
        let now = PadClock.now
        if let said = known[name], said.until > now { return said.has }
        if known.count > 300 { known = [:] }
        isOnlyAsking = true
        defer { isOnlyAsking = false }
        let has = menu(of: list, at: path) != nil
        known[name] = (has, now + 2)
        return has
    }

    /// The keyboard goes before the menu of a row opens, and stays where a pad only looks whether there is one.
    static func putKeyboardAway(in window: UIWindow?) {
        if !isOnlyAsking { window?.endEditing(true) }
    }

    static func menu(of list: UICollectionView, at path: IndexPath) -> UIContextMenuConfiguration? {
        guard let delegate = list.delegate else { return nil }
        let point = list.layoutAttributesForItem(at: path).map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? .zero
        if let made = delegate.collectionView?(list, contextMenuConfigurationForItemsAt: [path], point: point) { return made }
        return delegate.collectionView?(list, contextMenuConfigurationForItemAt: path, point: point)
    }

    private static func menu(over view: UIView, around thing: PadThing) -> UIMenu? {
        guard let (interaction, owner) = interaction(over: view) else { return nil }
        let middle = owner.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), from: view)
        return interaction.delegate?.contextMenuInteraction(interaction, configurationForMenuAtLocation: middle)?.padMenu
    }

    /// The nearest view up from here that has a menu of its own, no further than the row it is in.
    private static func interaction(over view: UIView) -> (UIContextMenuInteraction, UIView)? {
        var view: UIView? = view
        while let here = view, !(here is UIScrollView) {
            if let found = here.interactions.lazy.compactMap({ $0 as? UIContextMenuInteraction }).first, found.delegate != nil,
                !(here is UICollectionViewCell)
            {
                return (found, here)
            }
            view = here.superview
        }
        return nil
    }

    private static func press(_ control: UIControl, in sight: PadSight) -> Outcome {
        switch control {
        case let field as UITextField: field.becomeFirstResponder()
        case let toggle as UISwitch:
            toggle.setOn(!toggle.isOn, animated: true)
            toggle.sendActions(for: .valueChanged)
        case let segments as UISegmentedControl: turn(segments, .right, wraps: true)
        case is UISlider: return .nothing
        case let button as UIButton where button.menu != nil && button.showsMenuAsPrimaryAction: return .menu(button.menu ?? UIMenu())
        default:
            if let item = barItem(of: control, in: sight), item.primaryAction == nil, item.action == nil, let menu = item.menu {
                return .menu(menu)
            }
            let events = control.allControlEvents
            for event: UIControl.Event in [.touchDown, .touchUpInside, .primaryActionTriggered] where events.contains(event) {
                control.sendActions(for: event)
            }
            guard !events.isDisjoint(with: [.touchDown, .touchUpInside, .primaryActionTriggered]) else {
                return control.accessibilityActivate() ? .done : .nothing
            }
        }
        return .done
    }

    private static func choose(_ path: IndexPath, in list: UICollectionView) -> Outcome {
        guard let delegate = list.delegate, delegate.collectionView?(list, shouldHighlightItemAt: path) ?? true else { return .nothing }
        if list.allowsMultipleSelection, list.indexPathsForSelectedItems?.contains(path) == true {
            guard delegate.collectionView?(list, shouldDeselectItemAt: path) ?? true else { return .nothing }
            list.deselectItem(at: path, animated: true)
            delegate.collectionView?(list, didDeselectItemAt: path)
            return .done
        }
        guard list.allowsSelection, delegate.collectionView?(list, shouldSelectItemAt: path) ?? true else { return .nothing }
        list.selectItem(at: path, animated: false, scrollPosition: [])
        delegate.collectionView?(list, didSelectItemAt: path)
        if delegate.collectionView?(list, canPerformPrimaryActionForItemAt: path) ?? true {
            delegate.collectionView?(list, performPrimaryActionForItemAt: path)
        }
        return .done
    }

    /// Turns a slider, a switch of several choices or anything else that goes up and down one step.
    @discardableResult
    static func turn(_ thing: PadThing, _ way: PadDirection) -> Bool {
        if case .press(let press) = thing.kind, let view = press.view {
            way == .right ? view.accessibilityIncrement() : view.accessibilityDecrement()
            return true
        }
        guard case .control(let control) = thing.kind else { return false }
        switch control {
        case let segments as UISegmentedControl: return turn(segments, way, wraps: false)
        case let slider as UISlider:
            let before = slider.value
            let span = slider.maximumValue - slider.minimumValue
            slider.setValue(before + (way == .right ? 1 : -1) * span / 20, animated: true)
            guard slider.value != before else { return false }
            slider.sendActions(for: .valueChanged)
            slider.sendActions(for: .touchUpInside)
        default: way == .right ? control.accessibilityIncrement() : control.accessibilityDecrement()
        }
        return true
    }

    @discardableResult
    private static func turn(_ segments: UISegmentedControl, _ way: PadDirection, wraps: Bool) -> Bool {
        let count = segments.numberOfSegments
        guard count > 1 else { return false }
        var next = segments.selectedSegmentIndex
        repeat {
            next += way == .right ? 1 : -1
            if wraps { next = (next + count) % count }
        } while segments.indices.contains(next) && !segments.isEnabledForSegment(at: next)
        guard segments.indices.contains(next), next != segments.selectedSegmentIndex else { return false }
        segments.selectedSegmentIndex = next
        segments.sendActions(for: .valueChanged)
        return true
    }

    /// The bar button a control in a bar was drawn for, found by where the two are.
    static func barItem(of control: UIControl, in sight: PadSight) -> UIBarButtonItem? {
        guard let bar = control.padBar, let window = control.window else { return nil }
        let middle = control.convert(CGPoint(x: control.bounds.midX, y: control.bounds.midY), to: window)
        return bar.first { $0.frame(in: window).map { $0.insetBy(dx: -4, dy: -4).contains(middle) } ?? false }
    }

    private static func activate(_ view: UIView) -> Bool {
        var view: UIView? = view
        while let here = view, !(here is UIWindow) {
            if here.accessibilityActivate() { return true }
            view = here.superview
        }
        return false
    }
}

extension UISegmentedControl {
    fileprivate var indices: Range<Int> { 0..<numberOfSegments }
}

extension UIView {
    /// The items of the bar this is in.
    fileprivate var padBar: [UIBarButtonItem]? {
        var view = superview
        while let here = view {
            if let bar = here as? UINavigationBar {
                guard let item = bar.topItem else { return nil }
                let groups = item.leadingItemGroups + item.centerItemGroups + item.trailingItemGroups
                return (item.leftBarButtonItems ?? []) + (item.rightBarButtonItems ?? []) + groups.flatMap(\.barButtonItems)
            }
            if let bar = here as? UIToolbar { return bar.items }
            view = here.superview
        }
        return nil
    }
}
