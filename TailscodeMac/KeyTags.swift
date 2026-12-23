import AppKit
import ObjectiveC
import TailscodeCore

/// What a view that wears a key is named after.
enum KeyTag: Hashable {
    /// One of the app's shortcuts, which a person can move to another key.
    case shortcut(String)
    /// A key of the view's own surface, which nobody moves.
    case key(SurfaceKey)
    /// A key held with Command, which the table of keys never speaks of, as it is written.
    case command(String)
    /// The key the system presses a dialog's button by, which is read off the button.
    case equivalent

    /// Whether it is a key of the app's own, which works wherever those do, and not of the surface around it.
    var isTheApps: Bool {
        if case .shortcut = self { return true }
        return false
    }

    static func == (one: Self, other: Self) -> Bool { one.name == other.name }

    func hash(into hasher: inout Hasher) { hasher.combine(name) }

    var name: String {
        switch self {
        case .shortcut(let id): return id
        case .key(let key): return key.name
        case .command(let written): return written
        case .equivalent: return "button.key"
        }
    }
}

/// What a view asks of the letters beyond being pressed.
enum KeyPart {
    /// It is a small extra beside something larger, which gets the nearer letters.
    case detail
    /// What it does is done by something else with letters of its own.
    case twin
    /// It cannot be undone, so it is left to a pointer and to Tab.
    case guarded
}

/// A part of a view drawn in one piece that a pointer presses by itself, in the view's own coordinates.
struct KeyPiece {
    let frame: NSRect
    let words: String

    init(frame: NSRect, words: String) {
        self.frame = frame
        self.words = words
    }

    /// The part as VoiceOver is told of it.
    @MainActor
    init(_ part: DrawnPart) {
        self.init(frame: part.place, words: part.accessibilityLabel() ?? "")
    }
}

/// A view drawn in one piece whose parts are pressed one by one. It is asked for them at the moment
/// letters are given out, and takes the press on one as it takes a click on that spot.
@MainActor
protocol KeyPieced: NSView {
    var keyPieces: [KeyPiece] { get }
}

extension KeyPieced {
    /// What VoiceOver can press by itself, which is what a pointer can too.
    var keyPieces: [KeyPiece] {
        (accessibilityChildren() ?? []).compactMap { ($0 as? DrawnPart).map(KeyPiece.init) }
    }
}

/// A kind of view whose press is done by something else that has letters of its own: the backdrop of a
/// sheet that Escape closes, a strip that is only ever dragged.
@MainActor
protocol KeyTwin: NSView {}

/// What a list or a grid is told by, which says which of its rows a press does something on. Whether a
/// row can be selected does not tell: a heading that folds never is, nor a line that only leads somewhere.
@MainActor
protocol KeyRows: AnyObject {
    func answersPress(onRow row: Int, of list: NSView) -> Bool
    /// What a key on that row does, where a click on it is not enough.
    func pressForKey(onRow row: Int, of list: NSView) -> (@MainActor () -> Void)?
    /// What a row stands for, for a list that is drawn again while it is read: letters stay with that and
    /// not with the view, which may stand for another row the next moment.
    func nameOfRow(_ row: Int, of list: NSView) -> String?
}

extension KeyRows {
    func pressForKey(onRow row: Int, of list: NSView) -> (@MainActor () -> Void)? { nil }
    func nameOfRow(_ row: Int, of list: NSView) -> String? { nil }
}

/// A view that answers a click only while there is something for it to do.
@MainActor
protocol KeyAnswering: NSView {
    var answersPress: Bool { get }
}

/// A view that has to be held for a press on it to count. The last of its letters holds it for as long
/// as that key is down.
@MainActor
protocol KeyHeld: NSView {
    var countsOnceHeld: Bool { get }
    func keyTakesHold()
    func keyLetsGo()
}

/// A view that keeps some of its controls out of sight until a pointer rests on it, and shows them for
/// as long as letters are up.
@MainActor
protocol KeyRevealing: NSView {
    func revealForKeys(_ on: Bool)
}

/// What a view says about keys.
@MainActor
final class KeyManners {
    var tag: KeyTag?
    /// The keys that make the choices of a row of them, each under its place in the row.
    var choices: [Int: KeyTag] = [:]
    var part: KeyPart?
    var isSurface = false
    /// Whether its key is written on it or beside it already.
    var writesItsKey = false
    /// Whether Tab goes round what is in it by an order of its own.
    var keepsTab = false
    /// What giving it the keyboard comes to, where that is more than its focus.
    var enter: (() -> Void)?
    /// What opens its menu, where that is not a secondary click on it.
    var openMenu: (() -> Void)?
    /// The ends of its tooltips that name a key, which are taken off again when the key moves: its own
    /// under nothing, and that of each choice under its place.
    var keysInTips: [Int?: String] = [:]

    /// Every view that wears a key, wherever it is.
    static let tagged = NSHashTable<NSView>.weakObjects()

    fileprivate static var key: UInt8 = 0
}

extension NSView {
    var keyManners: KeyManners? { objc_getAssociatedObject(self, &KeyManners.key) as? KeyManners }

    fileprivate var manners: KeyManners {
        if let known = keyManners { return known }
        let made = KeyManners()
        objc_setAssociatedObject(self, &KeyManners.key, made, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return made
    }

    private func tag(_ tag: KeyTag?) {
        guard tag != keyManners?.tag else { return }
        manners.tag = tag
        keepTagged()
    }

    fileprivate func keepTagged() {
        guard let known = keyManners else { return }
        if known.tag == nil, known.choices.isEmpty { KeyManners.tagged.remove(self) } else { KeyManners.tagged.add(self) }
    }

    /// Names the shortcut that does what pressing this does, so it can wear the key.
    func wears(_ shortcut: String?) { tag(shortcut.map(KeyTag.shortcut)) }

    /// The same, for a key that is known by its tag.
    func wears(key: KeyTag?) { tag(key) }

    /// Names the key of its own surface that does what pressing this does.
    func answers(to key: String?, _ moment: SurfaceKey.Moment = .commanding) {
        tag(key.flatMap { SurfaceKey($0, moment) }.map(KeyTag.key))
    }

    /// Names the Command key that does what pressing this does, as it is written: `⌘1`.
    func answers(toCommand written: String?) { tag(written.map(KeyTag.command)) }

    /// Says that this part of a window reads keys of its own, which work only while the keyboard is in
    /// it.
    func isKeySurface() { manners.isSurface = true }

    /// Says that Tab goes round what is in this view by an order of its own.
    func keepsTab() { manners.keepsTab = true }

    func isKeyPart(_ part: KeyPart?) { manners.part = part }

    /// Says that its key is written on it or beside it for good, so it never wears one as well.
    func writesItsKey() { manners.writesItsKey = true }

    /// Says that a press on this gives it the keyboard, which then works it, and what that comes to
    /// where it is more than its focus: a prompt box has to start typing.
    func takesKeyboard(_ enter: (() -> Void)? = nil) {
        manners.enter = enter ?? { [weak self] in _ = self?.window?.makeFirstResponder(self) }
    }

    /// Says how this opens its menu, where that is not by a secondary click.
    func opensKeyMenu(_ open: @escaping () -> Void) { manners.openMenu = open }

    /// What shows of the view itself. What AppKit calls visible reaches past the bounds of a view that
    /// does not clip, out to whatever does clip it.
    var seenRect: NSRect { visibleRect.intersection(bounds) }

    /// The nearest part of the window around this view that reads keys of its own.
    var keySurface: NSView? {
        var view: NSView? = self
        while let current = view {
            if current.keyManners?.isSurface == true { return current }
            view = current.superview
        }
        return nil
    }
}

extension NSSegmentedControl {
    /// Names the key that makes one of its choices, or says that none does.
    func wears(_ tag: KeyTag?, onChoice index: Int) {
        guard tag != keyManners?.choices[index] else { return }
        manners.choices[index] = tag
        keepTagged()
    }
}
