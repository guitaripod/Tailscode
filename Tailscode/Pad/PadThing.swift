import ObjectiveC
import TailscodeCore
import UIKit

/// What the ring stands on, by what it is and not by where it is: a row by the item it shows, so it is still
/// the same one after the list has been laid out anew and its cell has gone to another row.
struct PadName: Hashable, @unchecked Sendable {
    let owner: ObjectIdentifier
    var item: AnyHashable?
    var piece: AnyHashable?
}

/// One thing a finger could press, as the pad finds it.
struct PadThing {
    enum Kind {
        case control(UIControl)
        case cell(UICollectionView, IndexPath)
        case row(UITableView, IndexPath)
        case press(PressGesture)
        case text(UITextView)
        case alert(UIView, UIAlertAction)
        case piece(any PadPieced, PadPiece)
    }

    let name: PadName
    let kind: Kind
    let view: UIView
    /// Where it is in the view, for what is a part of one.
    var part: CGRect?
    /// What an agent asks that it belongs to.
    var asker: (any PadAsking)?

    @MainActor
    func frame(in window: UIView) -> CGRect { view.convert(part ?? view.bounds, to: window) }
}

/// A part of a view that draws several things to press as one picture.
struct PadPiece {
    let id: AnyHashable
    let frame: CGRect
    let press: @MainActor () -> Void
}

/// A view with things to press that no view of their own stands for.
@MainActor
protocol PadPieced: UIView {
    var padPieces: [PadPiece] { get }
}

/// A list whose rows have a name of their own.
@MainActor
protocol PadItems {
    func padItem(at path: IndexPath) -> AnyHashable?
    func padPath(of item: AnyHashable) -> IndexPath?
}

extension UICollectionViewDiffableDataSource: PadItems {
    func padItem(at path: IndexPath) -> AnyHashable? { itemIdentifier(for: path).map(AnyHashable.init) }
    func padPath(of item: AnyHashable) -> IndexPath? { (item.base as? ItemIdentifierType).flatMap(indexPath(for:)) }
}

extension UITableViewDiffableDataSource: PadItems {
    func padItem(at path: IndexPath) -> AnyHashable? { itemIdentifier(for: path).map(AnyHashable.init) }
    func padPath(of item: AnyHashable) -> IndexPath? { (item.base as? ItemIdentifierType).flatMap(indexPath(for:)) }
}

/// A tap that a pad can make too: it remembers what it was made to do.
final class PressGesture: UITapGestureRecognizer {
    private weak var made: AnyObject?
    private let does: Selector?
    private var isPadPress = false

    override init(target: Any?, action: Selector?) {
        made = target as AnyObject?
        does = action
        super.init(target: target, action: action)
    }

    func press() {
        guard let does, let made else { return }
        isPadPress = true
        _ = made.perform(does, with: self)
        isPadPress = false
    }

    /// A press by a pad is in the middle, for an action that asks where the finger was.
    override func location(in view: UIView?) -> CGPoint {
        guard isPadPress, let own = self.view else { return super.location(in: view) }
        return own.convert(CGPoint(x: own.bounds.midX, y: own.bounds.midY), to: view)
    }
}

@MainActor private var groundKey: UInt8 = 0
@MainActor private var actionsKey: UInt8 = 0
@MainActor private var providerKey: UInt8 = 0

extension UIView {
    /// What it takes to press this with a pad, for what counts only once it has been held.
    var padGround: PadScene.Ground {
        get { (objc_getAssociatedObject(self, &groundKey) as? Holding)?.ground ?? .plain }
        set { objc_setAssociatedObject(self, &groundKey, Holding(newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

private final class Holding {
    let ground: PadScene.Ground
    init(_ ground: PadScene.Ground) { self.ground = ground }
}

private final class Keeping<Value> {
    let value: Value
    init(_ value: Value) { self.value = value }
}

extension UIContextMenuConfiguration {
    /// A context menu whose actions a pad can list as well, which the system's own keeps to itself.
    static func offering(
        identifier: (any NSCopying)? = nil, previewProvider: UIContextMenuContentPreviewProvider? = nil,
        actionProvider: @escaping UIContextMenuActionProvider
    ) -> UIContextMenuConfiguration {
        let made = UIContextMenuConfiguration(identifier: identifier, previewProvider: previewProvider, actionProvider: actionProvider)
        objc_setAssociatedObject(made, &actionsKey, Keeping(actionProvider), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return made
    }

    var padMenu: UIMenu? { (objc_getAssociatedObject(self, &actionsKey) as? Keeping<UIContextMenuActionProvider>)?.value([]) }
}

extension UIDeferredMenuElement {
    typealias Offer = (@escaping ([UIMenuElement]) -> Void) -> Void

    /// A part of a menu that is made as it is opened, for a pad's menu as well as for the system's.
    static func offered(_ provider: @escaping Offer) -> UIDeferredMenuElement {
        let made = UIDeferredMenuElement.uncached(provider)
        objc_setAssociatedObject(made, &providerKey, Keeping(provider), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return made
    }

    var padProvider: Offer? { (objc_getAssociatedObject(self, &providerKey) as? Keeping<Offer>)?.value }
}
