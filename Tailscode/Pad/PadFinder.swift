import TailscodeCore
import UIKit

/// Everything on screen the ring can stand on, found by looking at the views as they are, so a screen takes
/// part without having to say what is on it.
@MainActor
struct PadSight {
    var look = PadLook<PadName>()
    var things: [PadThing] = []
    var areas: [UIScrollView] = []
    /// The screen in front: what is presented over everything, or the window's own.
    var front: UIViewController?
    var isSheet = false
    /// What is drawn over that screen and hides it, such as the side bar.
    var cover: UIView?
    /// The box that has the keyboard.
    var writing: (any UIView & UITextInput)?

    func thing(_ name: PadName?) -> PadThing? { name.flatMap { name in things.first { $0.name == name } } }

    /// The page a stick scrolls when the ring is on this: what it is in, or the largest there is.
    func page(of name: PadName?, along vertical: Bool = true) -> UIScrollView? {
        var area = name.flatMap { look.names.firstIndex(of: $0) }.flatMap { look.spots[$0].area }
        while let index = area {
            let view = areas[index]
            if view.padRuns(vertical) { return view }
            area = look.areas[index].within
        }
        return areas.filter { $0.padRuns(vertical) }.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
}

extension UIScrollView {
    var padInset: UIEdgeInsets { adjustedContentInset }

    func padRuns(_ vertical: Bool) -> Bool {
        vertical
            ? contentSize.height + padInset.top + padInset.bottom > bounds.height + 1
            : contentSize.width + padInset.left + padInset.right > bounds.width + 1
    }

    /// The offsets it rests at with its beginning and with its end in sight.
    var padLimits: (low: CGPoint, high: CGPoint) {
        let low = CGPoint(x: -padInset.left, y: -padInset.top)
        return (
            low,
            CGPoint(
                x: max(low.x, contentSize.width + padInset.right - bounds.width),
                y: max(low.y, contentSize.height + padInset.bottom - bounds.height))
        )
    }
}

@MainActor
struct PadFinder {
    private let window: UIWindow
    private var sight = PadSight()
    private var seen: Set<PadName> = []

    /// What a look leaves out: the ring and the hints themselves.
    static let overlay = 0x9AD

    private struct Around {
        var area: Int?
        var row: PadName?
        /// What cuts off what is in here, and so what of it can be in sight.
        var clip: CGRect
        var alert: UIAlertController?
        var asker: (any PadAsking)?
    }

    static func look(in window: UIWindow, under cover: UIView? = nil) -> PadSight {
        var finder = PadFinder(window: window)
        finder.sight.cover = cover
        finder.look()
        return finder.sight
    }

    private init(window: UIWindow) { self.window = window }

    private mutating func look() {
        let front = Self.front(of: window)
        sight.front = front.controller
        sight.isSheet = front.isSheet
        if front.isSheet { sight.cover = nil }
        guard let view = front.isSheet ? front.controller?.view : sight.cover ?? window else { return }
        walk(view, Around(clip: window.bounds, alert: front.controller as? UIAlertController))
    }

    /// What is on top: the last thing presented that covers what is under it. A search that is open belongs to
    /// the page it searches.
    static func front(of window: UIWindow) -> (controller: UIViewController?, isSheet: Bool) {
        var front = window.rootViewController
        var isSheet = false
        while let next = front?.presentedViewController, !next.isBeingDismissed {
            if next is UISearchController { break }
            front = next
            isSheet = true
        }
        return (front, isSheet)
    }

    private mutating func walk(_ view: UIView, _ around: Around) {
        guard !view.isHidden, view.alpha > 0.02, view.isUserInteractionEnabled, view.tag != Self.overlay else { return }
        var around = around
        let frame = view.convert(view.bounds, to: window)
        if view.clipsToBounds, !(view is UIScrollView) {
            around.clip = around.clip.intersection(frame)
            guard !around.clip.isNull, around.clip.width > 1, around.clip.height > 1 else { return }
        }
        if let scroll = view as? UIScrollView, !(view is UITextView) {
            around = enter(scroll, frame, around)
            guard !around.clip.isNull else { return }
        }
        if let alert = around.alert, let action = Self.action(at: view, in: alert) {
            add(.alert(view, action), PadName(owner: ObjectIdentifier(action)), Self.whole(view, in: window), around)
            return
        }
        if let cell = view as? UICollectionViewCell, let list = Self.list(of: cell) {
            around.row = stand(on: cell, in: list, around)
        } else if let cell = view as? UITableViewCell, let table = Self.table(of: cell), let path = table.indexPath(for: cell) {
            around.row = stand(on: cell, in: table, at: path, around)
        }
        if let asker = view as? any PadAsking { around.asker = asker }
        if view.isFirstResponder, let box = view as? any UIView & UITextInput { sight.writing = box }
        if let pieced = view as? any PadPieced {
            for piece in pieced.padPieces {
                add(.piece(pieced, piece), name(of: view, around, piece: piece.id), view, around, part: piece.frame)
            }
        }
        if let control = view as? UIControl {
            guard control.isEnabled else { return }
            if Self.isPressed(control) {
                add(.control(control), name(of: control, around), control, around)
                if !(control is UISegmentedControl) { return }
            }
        } else if let text = view as? UITextView, text.isEditable {
            add(.text(text), name(of: text, around), text, around)
            return
        } else if let press = view.gestureRecognizers?.lazy.compactMap({ $0 as? PressGesture }).first(where: \.isEnabled) {
            add(.press(press), name(of: view, around), view, around)
        }
        for child in view.subviews { walk(child, around) }
    }

    /// The name of something in a row is the row's and its place in it, because the view itself will show
    /// another row in a moment.
    private func name(of view: UIView, _ around: Around, piece: AnyHashable? = nil) -> PadName {
        guard let row = around.row else { return PadName(owner: ObjectIdentifier(view), piece: piece) }
        let place = sight.look.names.count { $0.owner == row.owner && $0.item == row.item }
        return PadName(owner: row.owner, item: row.item, piece: piece ?? AnyHashable(place))
    }

    private mutating func add(_ kind: PadThing.Kind, _ name: PadName, _ view: UIView, _ around: Around, part: CGRect? = nil) {
        let thing = PadThing(name: name, kind: kind, view: view, part: part, asker: around.asker)
        let frame = thing.frame(in: window)
        guard frame.width > 4, frame.height > 4, !seen.contains(name) else { return }
        let shown = frame.intersection(around.clip)
        if around.area == nil || (!shown.isNull && shown.width > 3 && shown.height > 3) {
            guard !shown.isNull, isReached(shown, view) else { return }
        }
        if let asker = around.asker, !sight.things.contains(where: { $0.asker === asker }) { sight.look.asks.append(sight.things.count) }
        seen.insert(name)
        if case .alert(_, let action) = kind, around.alert?.preferredAction === action { sight.look.home = sight.things.count }
        sight.things.append(thing)
        sight.look.names.append(name)
        sight.look.spots.append(PadSpot(frame: SplitRect(frame), area: around.area))
        if turns(kind) { sight.look.turns.insert(sight.things.count - 1) }
    }

    /// Whether left and right do something to it and do not leave it.
    private func turns(_ kind: PadThing.Kind) -> Bool {
        switch kind {
        case .control(let control):
            return control is UISlider || control is UISegmentedControl || control.accessibilityTraits.contains(.adjustable)
        case .press(let press): return press.view?.accessibilityTraits.contains(.adjustable) == true
        case .text(let text): return text.isFirstResponder && text.hasText
        default: return false
        }
    }

    /// Whether a finger there would come to it, which it would not under a panel or a bar.
    private func isReached(_ shown: CGRect, _ view: UIView) -> Bool {
        for share in [0.5, 0.2, 0.8] {
            let point = CGPoint(x: shown.minX + shown.width * share, y: shown.midY)
            guard let hit = window.hitTest(point, with: nil) else { continue }
            if hit === view || hit.isDescendant(of: view) || view.isDescendant(of: hit) && !(hit is UIControl) && hit !== window { return true }
        }
        return false
    }

    private mutating func enter(_ scroll: UIScrollView, _ frame: CGRect, _ around: Around) -> Around {
        var around = around
        let inset = scroll.padInset
        let inside = CGRect(
            x: frame.minX + max(0, inset.left), y: frame.minY + max(0, inset.top),
            width: frame.width - max(0, inset.left) - max(0, inset.right), height: frame.height - max(0, inset.top) - max(0, inset.bottom))
        let clip = around.clip.intersection(inside)
        around.clip = clip
        guard !clip.isNull, scroll.isScrollEnabled, scroll.padRuns(true) || scroll.padRuns(false) else { return around }
        let limits = scroll.padLimits, at = scroll.contentOffset
        var room: Set<PadDirection> = []
        if at.y > limits.low.y + 1 { room.insert(.up) }
        if at.y < limits.high.y - 1 { room.insert(.down) }
        if at.x > limits.low.x + 1 { room.insert(.left) }
        if at.x < limits.high.x - 1 { room.insert(.right) }
        sight.areas.append(scroll)
        sight.look.areas.append(PadArea(frame: SplitRect(clip), room: room, within: around.area))
        around.area = sight.areas.count - 1
        return around
    }

    private mutating func stand(on cell: UICollectionViewCell, in list: UICollectionView, _ around: Around) -> PadName? {
        guard let path = list.indexPath(for: cell) else { return around.row }
        let item = (list.dataSource as? any PadItems)?.padItem(at: path) ?? AnyHashable(path)
        let name = PadName(owner: ObjectIdentifier(list), item: item)
        if Self.isChosen(path, in: list, named: name) { add(.cell(list, path), name, cell, around) }
        return name
    }

    private mutating func stand(on cell: UITableViewCell, in table: UITableView, at path: IndexPath, _ around: Around) -> PadName? {
        let item = (table.dataSource as? any PadItems)?.padItem(at: path) ?? AnyHashable(path)
        let name = PadName(owner: ObjectIdentifier(table), item: item)
        let answers = table.delegate?.responds(to: #selector(UITableViewDelegate.tableView(_:didSelectRowAt:))) ?? false
        if answers, cell.selectionStyle != .none, table.delegate?.tableView?(table, shouldHighlightRowAt: path) ?? true {
            add(.row(table, path), name, cell, around)
        }
        return name
    }

    /// Whether choosing this row does something, or it has a menu.
    private static func isChosen(_ path: IndexPath, in list: UICollectionView, named name: PadName) -> Bool {
        guard let delegate = list.delegate else { return false }
        let answers =
            delegate.responds(to: #selector(UICollectionViewDelegate.collectionView(_:didSelectItemAt:)))
            || delegate.responds(to: #selector(UICollectionViewDelegate.collectionView(_:performPrimaryActionForItemAt:)))
        if answers, list.allowsSelection, delegate.collectionView?(list, shouldHighlightItemAt: path) ?? true,
            delegate.collectionView?(list, shouldSelectItemAt: path) ?? true
        {
            return true
        }
        return PadPresser.hasMenu(list, at: path, named: name)
    }

    private static func isPressed(_ control: UIControl) -> Bool {
        if control is UIRefreshControl || control is UIPageControl { return false }
        if control is UITextField || control is UISwitch || control is UISlider || control is UISegmentedControl { return true }
        if let button = control as? UIButton, button.menu != nil { return true }
        return !control.allControlEvents.isDisjoint(with: [.touchUpInside, .primaryActionTriggered, .touchDown, .valueChanged])
    }

    private static func list(of cell: UIView) -> UICollectionView? {
        var view = cell.superview
        while let here = view {
            if let list = here as? UICollectionView { return list }
            view = here.superview
        }
        return nil
    }

    private static func table(of cell: UIView) -> UITableView? {
        var view = cell.superview
        while let here = view {
            if let table = here as? UITableView { return table }
            view = here.superview
        }
        return nil
    }

    /// The action an alert's label stands for: the system draws them itself and says nothing of which is which.
    private static func action(at view: UIView, in alert: UIAlertController) -> UIAlertAction? {
        guard let label = view as? UILabel, let text = label.text, !text.isEmpty else { return nil }
        return alert.actions.first { $0.title == text && $0.isEnabled }
    }

    /// All of the button an alert's label is in.
    private static func whole(_ label: UIView, in window: UIWindow) -> UIView {
        var best = label
        var view = label.superview
        while let here = view, here.bounds.height < 90, here.bounds.width < window.bounds.width - 4, !(here is UIScrollView) {
            if here.bounds.height >= best.bounds.height { best = here }
            if String(describing: type(of: here)).contains("Action") { best = here }
            view = here.superview
        }
        return best
    }
}

extension SplitRect {
    init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
