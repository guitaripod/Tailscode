import AppKit
import ObjectiveC
import TailscodeCore
import WebKit

/// Everything there is to press on one window at one moment.
@MainActor
struct PadSight {
    var things: [PadThing] = []
    var areas: [NSScrollView] = []
    var look = PadLook<PadName>()

    func index(_ name: PadName?) -> Int? { name.flatMap { look.names.firstIndex(of: $0) } }
    func thing(_ name: PadName?) -> PadThing? { index(name).map { things[$0] } }

    /// The page around a thing, the innermost that scrolls that way, or the largest on the window.
    func page(of name: PadName?, upAndDown: Bool = true) -> NSScrollView? {
        var next = index(name).flatMap { look.spots[$0].area }
        while let at = next {
            if areas[at].padRuns(upAndDown) { return areas[at] }
            next = look.areas[at].within
        }
        guard upAndDown || index(name) == nil else { return nil }
        return areas.indices.filter { areas[$0].padRuns(upAndDown) }
            .max { look.areas[$0].frame.width * look.areas[$0].frame.height < look.areas[$1].frame.width * look.areas[$1].frame.height }
            .map { areas[$0] }
    }
}

/// Finds everything a pointer could press in a window by walking what shows in it. A thing counts when a click
/// on it would really reach it, so whatever lies under a sheet or out of sight is left out.
@MainActor
struct PadFinder {
    private struct Path {
        var clip: NSRect
        var area: Int?
        var asker: (any PadAsking)?
        var isInside = false
    }

    private struct Candidate {
        let kind: PadThing.Kind
        let view: NSView
        let part: NSRect
        let item: AnyHashable?
        let seen: NSRect
        let path: Path
    }

    private let window: NSWindow
    private let root: NSView
    private var candidates: [Candidate] = []
    private var known: Set<ObjectIdentifier> = []
    private var areas: [(view: NSScrollView, area: PadArea)] = []

    /// The least of something that has to show for the ring to go to it.
    private static let least: CGFloat = 6

    /// The view that holds everything a window draws, its title bar among it.
    static func root(of window: NSWindow) -> NSView? { window.contentView?.superview ?? window.contentView }

    /// - Parameters:
    ///   - part: all there is to press while it is up, such as a sheet inside the window.
    ///   - home: what the page is about, where the ring begins.
    static func look(at window: NSWindow, within part: NSView? = nil, home: NSView? = nil) -> PadSight {
        guard let root = root(of: window) else { return PadSight() }
        var finder = PadFinder(window: window, root: root)
        let top = part ?? root
        finder.walk(top, Path(clip: top.convert(top.bounds, to: nil).intersection(root.bounds)))
        return finder.sight(home)
    }

    private init(window: NSWindow, root: NSView) { (self.window, self.root) = (window, root) }

    private func sight(_ home: NSView?) -> PadSight {
        var sight = PadSight(areas: areas.map(\.view))
        for candidate in candidates {
            guard let spot = reached(candidate) else { continue }
            let name = PadName(owner: ObjectIdentifier(candidate.view), item: candidate.item)
            let own = named(candidate) ?? name
            sight.things.append(
                PadThing(name: own, kind: candidate.kind, view: candidate.view, part: candidate.part, spot: spot, asker: candidate.path.asker))
            sight.look.names.append(own)
            sight.look.spots.append(
                PadSpot(frame: SplitRect(candidate.view.convert(candidate.part, to: nil), in: window), area: candidate.path.area))
        }
        sight.look.areas = areas.map(\.area)
        sight.look.home = home.flatMap { home in sight.things.firstIndex { $0.view.isDescendant(of: home) } }
        for (index, thing) in sight.things.enumerated() {
            if case .turn = thing.kind { sight.look.turns.insert(index) }
            if case .text = thing.kind, window.padWriting === thing.view, thing.view.padHasWords { sight.look.turns.insert(index) }
        }
        var asked: Set<ObjectIdentifier> = []
        sight.look.asks = sight.things.indices.filter { index in
            sight.things[index].asker.map { asked.insert(ObjectIdentifier($0)).inserted } ?? false
        }
        return sight
    }

    private func named(_ candidate: Candidate) -> PadName? {
        guard case .row(let table, let row) = candidate.kind else { return nil }
        let item = (table.delegate as? any PadItems)?.padItem(at: row) ?? AnyHashable(row)
        return PadName(owner: ObjectIdentifier(table), item: item)
    }

    private mutating func walk(_ view: NSView, _ path: Path) {
        guard !view.isHidden, view.alphaValue > 0.05, !(view is PadOverlay), !(view is NSScroller) else { return }
        var path = path
        if view.clipsToBounds || view is NSClipView || view.layer?.masksToBounds == true {
            path.clip = path.clip.intersection(view.convert(view.bounds, to: nil))
            guard !path.clip.isEmpty else { return }
        }
        if let asker = view as? any PadAsking { path.asker = asker }
        if let page = view as? NSScrollView, page.documentView != nil { path.area = add(page, path) }
        let before = candidates.count
        guard take(view, path) else { return }
        path.isInside = path.isInside || candidates.count > before
        for each in view.subviews { walk(each, path) }
    }

    private mutating func add(_ page: NSScrollView, _ path: Path) -> Int? {
        guard page.padRuns(true) || page.padRuns(false) else { return path.area }
        let seen = page.convert(page.contentView.frame, to: nil).intersection(path.clip)
        guard seen.width > 20, seen.height > 20 else { return path.area }
        let at = page.padAt, limits = page.padLimits
        var room: Set<PadDirection> = []
        if at.y > limits.low.y + 1 { room.insert(.up) }
        if at.y < limits.high.y - 1 { room.insert(.down) }
        if at.x > limits.low.x + 1 { room.insert(.left) }
        if at.x < limits.high.x - 1 { room.insert(.right) }
        areas.append((page, PadArea(frame: SplitRect(seen, in: window), room: room, within: path.area)))
        return areas.count - 1
    }

    /// Takes in what this view answers a press with, and says whether there can be more inside it.
    private mutating func take(_ view: NSView, _ path: Path) -> Bool {
        switch view {
        case let button as ColosseumButton:
            if button.control != nil { keep(.control(button), button, path) }
        case let button as NSButton:
            guard button.isEnabled, !isFrame(button) else { return false }
            keep(Self.readsMouse(button) ? .click : .control(button), button, path)
        case let segments as NSSegmentedControl:
            guard segments.isEnabled else { return false }
            for index in 0..<segments.segmentCount where segments.isEnabled(forSegment: index) {
                keep(.segment(segments, index), segments, path, part: Self.choice(index, of: segments), item: index)
            }
        case let text as NSTextView:
            if text.isEditable { keep(.text, text, path) } else { addLinks(of: text, path) }
        case let field as NSTextField:
            if field.isEditable { if field.isEnabled { keep(.text, field, path) } } else if Self.answersClicks(field) { keep(.click, field, path) }
        case let table as NSTableView: addRows(of: table, path)
        case is NSSlider, is NSStepper: if let control = view as? NSControl, control.isEnabled { keep(.turn(control), control, path) }
        case let control as NSSwitch: if control.isEnabled { keep(.control(control), control, path) }
        case is NSDatePicker, is WKWebView, is MacTerminalView: keep(.focus, view, path)
        default:
            if Self.answersClicks(view) { keep(.click, view, path) }
            return true
        }
        return false
    }

    private func isFrame(_ button: NSButton) -> Bool {
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].contains { window.standardWindowButton($0) === button }
    }

    private mutating func keep(_ kind: PadThing.Kind, _ view: NSView, _ path: Path, part: NSRect? = nil, item: AnyHashable? = nil) {
        let part = part ?? view.bounds, seen = view.convert(part, to: nil).intersection(path.clip)
        guard seen.width >= Self.least, seen.height >= Self.least else { return }
        known.insert(ObjectIdentifier(view))
        candidates.append(Candidate(kind: kind, view: view, part: part, item: item, seen: seen, path: path))
    }

    /// Where one choice of a row of them stands, by the widths they were given.
    private static func choice(_ index: Int, of control: NSSegmentedControl) -> NSRect {
        let given = (0..<control.segmentCount).map { control.width(forSegment: $0) }
        let widths = given.allSatisfy { $0 > 0 } ? given : given.map { _ in 1 }
        let scale = control.bounds.width / max(1, widths.reduce(0, +))
        return NSRect(x: widths[..<index].reduce(0, +) * scale, y: 0, width: widths[index] * scale, height: control.bounds.height)
    }

    /// The rows in sight, where a press on one does something, and whatever stands in them.
    private mutating func addRows(of table: NSTableView, _ path: Path) {
        var rows: [(NSTableRowView, Int)] = []
        table.enumerateAvailableRowViews { rows.append(($0, $1)) }
        let isInset = [NSTableView.Style.sourceList, .inset].contains(table.effectiveStyle)
        for (view, row) in rows where !view.isHidden {
            let answers = table.delegate?.tableView?(table, isGroupRow: row) != true
                && table.delegate?.tableView?(table, shouldSelectRow: row) != false
                && (table.action != nil || table.doubleAction != nil || table.selectionHighlightStyle != .none)
            var path = path
            if answers {
                keep(.row(table, row), view, path, part: isInset ? view.bounds.insetBy(dx: 10, dy: 0) : nil)
                path.isInside = true
            }
            for each in view.subviews { walk(each, path) }
        }
    }

    /// The links in words that can only be read, each where it begins.
    private mutating func addLinks(of text: NSTextView, _ path: Path) {
        guard let storage = text.textStorage, storage.length > 0 else { return }
        var found: [(Any, NSRange)] = []
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { link, range, _ in
            if let link { found.append((link, range)) }
        }
        for (index, (link, range)) in found.enumerated() {
            let onScreen = text.firstRect(forCharacterRange: range, actualRange: nil)
            guard onScreen.width > 0 else { continue }
            let part = text.convert(window.convertFromScreen(onScreen), from: nil)
            keep(.link(text, link, range.location), text, path, part: part, item: index)
        }
    }

    /// A spot of it where a click would reach it and nothing that lies on it.
    private func reached(_ candidate: Candidate) -> NSPoint? {
        let seen = candidate.seen
        for (across, down) in [(0.5, 0.5), (0.08, 0.5), (0.92, 0.5), (0.3, 0.5), (0.7, 0.5), (0.5, 0.15), (0.5, 0.85), (0.08, 0.15), (0.92, 0.85)] {
            let point = NSPoint(x: seen.minX + seen.width * across, y: seen.minY + seen.height * down)
            guard let hit = root.hitTest(point) else { continue }
            if owner(of: hit) === candidate.view || Self.stands(hit, for: candidate.view) { return point }
        }
        return nil
    }

    private func owner(of hit: NSView) -> NSView? {
        var view: NSView? = hit
        while let current = view {
            if known.contains(ObjectIdentifier(current)) { return current }
            view = current.superview
        }
        return nil
    }

    /// Whether it is one of the buttons of the bar along the top of a window.
    static func isInToolbar(_ view: NSView) -> Bool {
        var next: NSView? = view
        while let here = next {
            if String(describing: type(of: here)).hasPrefix("NSToolbar") { return true }
            next = here.superview
        }
        return false
    }

    /// A button the system makes out of a toolbar's item is pressed through the view that holds it, and a row
    /// of a list through the list wherever nothing in the row stands.
    private static func stands(_ hit: NSView, for view: NSView) -> Bool {
        guard view.superview === hit else { return false }
        if view is NSTableRowView { return hit is NSTableView }
        return view is NSButton && !readsMouse(view) && String(describing: type(of: hit)).hasPrefix("NSToolbar")
    }
}

/// Whether a click on a view does something the app wrote.
extension PadFinder {
    static func answersClicks(_ view: NSView) -> Bool { readsMouse(view) || hearsClicks(view) }

    /// Whether the app put a gesture on this view that a single click makes. The system keeps some of its own on
    /// its bars and frames, which do nothing for a person.
    private static func hearsClicks(_ view: NSView) -> Bool {
        view.gestureRecognizers.contains { gesture in
            guard let click = gesture as? NSClickGestureRecognizer, let told = click.target, let does = click.action else { return false }
            return click.isEnabled && click.buttonMask & 1 == 1 && click.numberOfClicksRequired == 1
                && isWrittenHere(does, by: type(of: told as AnyObject))
        }
    }

    /// Whether the app wrote what this kind of view does with the mouse, rather than the system. Read once for
    /// each kind.
    static func readsMouse(_ view: NSView) -> Bool {
        let kind = ObjectIdentifier(type(of: view))
        if let known = mouseReaders[kind] { return known }
        let reads = [#selector(NSResponder.mouseDown(with:)), #selector(NSResponder.mouseUp(with:))].contains {
            isWrittenHere($0, by: type(of: view))
        }
        mouseReaders[kind] = reads
        return reads
    }

    private static var mouseReaders: [ObjectIdentifier: Bool] = [:]

    static func isWrittenHere(_ selector: Selector, by kind: AnyClass) -> Bool {
        guard let method = class_getInstanceMethod(kind, selector) else { return false }
        let written = method_getImplementation(method)
        var definer: AnyClass = kind
        while let above = class_getSuperclass(definer), class_getInstanceMethod(above, selector).map(method_getImplementation) == written {
            definer = above
        }
        guard let image = class_getImageName(definer).map({ String(cString: $0) }) else { return false }
        return !image.hasPrefix("/System/") && !image.hasPrefix("/usr/lib/")
    }
}

extension NSScrollView {
    /// How far it can be scrolled each way, and where it is, down from the top of its page.
    var padLimits: (low: NSPoint, high: NSPoint) {
        guard let page = documentView else { return (.zero, .zero) }
        let insets = contentView.contentInsets, room = contentView.bounds.size
        let low = NSPoint(x: page.frame.minX - insets.left, y: page.frame.minY - (contentView.isFlipped ? insets.top : insets.bottom))
        let high = NSPoint(
            x: page.frame.maxX + insets.right - room.width, y: page.frame.maxY + (contentView.isFlipped ? insets.bottom : insets.top) - room.height)
        let up = (low: low, high: NSPoint(x: max(low.x, high.x), y: max(low.y, high.y)))
        guard !contentView.isFlipped else { return up }
        return (NSPoint(x: up.low.x, y: -up.high.y), NSPoint(x: up.high.x, y: -up.low.y))
    }

    var padAt: NSPoint {
        get {
            let origin = contentView.bounds.origin
            return contentView.isFlipped ? origin : NSPoint(x: origin.x, y: -origin.y)
        }
        set {
            contentView.scroll(to: contentView.isFlipped ? newValue : NSPoint(x: newValue.x, y: -newValue.y))
            reflectScrolledClipView(contentView)
        }
    }

    func padRuns(_ upAndDown: Bool) -> Bool {
        let limits = padLimits
        return upAndDown ? limits.high.y - limits.low.y > 1 : limits.high.x - limits.low.x > 1
    }

    func padKept(_ point: NSPoint) -> NSPoint {
        let limits = padLimits
        return NSPoint(x: min(max(point.x, limits.low.x), limits.high.x), y: min(max(point.y, limits.low.y), limits.high.y))
    }
}

extension NSWindow {
    /// The box that is being written in.
    var padWriting: NSView? {
        guard let text = firstResponder as? NSTextView, text.isEditable else { return nil }
        return text.isFieldEditor ? text.delegate as? NSView : text
    }
}

extension NSView {
    var padHasWords: Bool { !((self as? NSTextView)?.string ?? (self as? NSTextField)?.stringValue ?? "").isEmpty }
}
