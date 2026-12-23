import AppKit
import ObjectiveC
import TailscodeCore

/// What the ring stands on, by what it is and not by where it is: a row by the chat it shows, so it is still
/// the same one after the list has been drawn anew.
struct PadName: Hashable, @unchecked Sendable {
    let owner: ObjectIdentifier
    var item: AnyHashable?
}

/// One thing a pointer could press, as the pad finds it.
struct PadThing {
    enum Kind {
        case control(NSControl)
        /// Something that has to be clicked, because only the click says where on it.
        case click
        case row(NSTableView, Int)
        case segment(NSSegmentedControl, Int)
        case link(NSTextView, Any, Int)
        /// Something to write in.
        case text
        /// Something that takes the keyboard and is worked with it.
        case focus
        /// Something left and right turn down and up.
        case turn(NSControl)
    }

    let name: PadName
    let kind: Kind
    let view: NSView
    /// Where all of it is in the view.
    let part: NSRect
    /// Where a press lands on it, in the window.
    let spot: NSPoint
    /// What an agent asks that it belongs to.
    var asker: (any PadAsking)?

    /// Where it is on the window, down from its top.
    @MainActor
    func frame(in window: NSWindow) -> SplitRect { SplitRect(view.convert(part, to: nil), in: window) }

    /// How round its corners are.
    @MainActor
    var radius: Double {
        switch kind {
        case .link: return min(5, part.height / 2)
        case .segment: return min(8, part.height / 2)
        default: return view.padRadius
        }
    }
}

/// A list whose rows have a name of their own.
@MainActor
protocol PadItems {
    func padItem(at row: Int) -> AnyHashable?
}

/// Something on a page that an agent waits for an answer on. The ring goes there by itself while the hand
/// rests, and the button that denies answers it.
@MainActor
protocol PadAsking: NSView {
    /// What says no, where anything does.
    var padRefusal: (@MainActor () -> Void)? { get }
}

extension SplitRect {
    /// A place in a window's own coordinates, which run up, as a place on a page, which run down.
    @MainActor
    init(_ rect: NSRect, in window: NSWindow) {
        self.init(x: rect.minX, y: window.frame.height - rect.maxY, width: rect.width, height: rect.height)
    }
}

extension NSView {
    /// What pressing it takes, where that is more than a press.
    var padGround: PadScene.Ground {
        get { (objc_getAssociatedObject(self, &PadKeysOfViews.ground) as? Int).flatMap { $0 == 1 ? .held : .holdsItself } ?? .plain }
        set { objc_setAssociatedObject(self, &PadKeysOfViews.ground, newValue == .held ? 1 : newValue == .holdsItself ? 2 : nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

@MainActor
private enum PadKeysOfViews {
    static var ground: UInt8 = 0
}
