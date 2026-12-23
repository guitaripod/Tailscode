import AppKit
import ObjectiveC
import TailscodeCore
import WebKit

/// Something a pointer could press in a window, and how a key presses it.
@MainActor
struct KeyTarget {
    enum Deed {
        /// A control that presses itself.
        case press
        /// Something that takes the keyboard: a field, a slider, a page.
        case focus
        /// A view that has to be clicked, because only the click says where on it.
        case click
        case segment(Int)
        case link(Any, Int)
        case run(@MainActor () -> Void)
    }

    weak var view: NSView?
    let deed: Deed
    /// The part of it that shows, in the window's own coordinates.
    let frame: NSRect
    /// Where a press lands, from the view's own origin, so it stays on it when the view moves.
    let spot: NSPoint
    /// When it is given its letters.
    var turn = KeyHints.Turn.first
    /// What opens its menu, where that is not a secondary click on it.
    var menu: (@MainActor () -> Void)?
    /// What it is called, where the view it is on is called something else.
    var called: String?

    /// The letter that stands on it because that key presses it from anywhere, as on the answers to an
    /// approval. The same letter chooses it while letters are up.
    var letter: Character? {
        guard let key = (view as? SymbolChip)?.keyNote, key.count == 1, let letter = key.first, letter.isLetter else {
            return nil
        }
        return letter
    }

    /// Events the layer makes itself carry this number, so nothing takes them for a hand on the mouse.
    static let mark = 0x6B65

    func press(menu wantsMenu: Bool) {
        guard let view, let window = view.window else { return }
        let point = view.convert(spot, to: nil)
        if wantsMenu {
            if let menu { return menu() }
            if case .run = deed, !(view is NSTableRowView) { return }
            if let open = view.keyManners?.openMenu { return open() }
            return Self.post([.rightMouseDown, .rightMouseUp], at: point, in: window)
        }
        switch deed {
        case .press: (view as? NSControl)?.performClick(nil)
        case .focus: take(view, in: window)
        case .click: Self.post([.leftMouseDown, .leftMouseUp], at: point, in: window)
        case .segment(let index): (view as? NSSegmentedControl).map { choose(index, of: $0) }
        case .link(let link, let index):
            if let text = view as? NSTextView { return text.clicked(onLink: link, at: index) }
            (link as? URL ?? (link as? String).flatMap(URL.init(string:))).map { _ = NSWorkspace.shared.open($0) }
        case .run(let run): run()
        }
    }

    private func take(_ view: NSView, in window: NSWindow) {
        if let enter = view.keyManners?.enter { return enter() }
        window.handKeyboard(to: view)
    }

    private func choose(_ index: Int, of control: NSSegmentedControl) {
        if control.trackingMode == .selectAny {
            control.setSelected(!control.isSelected(forSegment: index), forSegment: index)
        } else {
            control.selectedSegment = index
        }
        control.sendAction(control.action, to: control.target)
    }

    /// A click as a hand makes it, through the application's own queue, so whatever reads clicks on the
    /// way reads this one too.
    static func post(_ kinds: [NSEvent.EventType], at point: NSPoint, in window: NSWindow) {
        for kind in kinds {
            let isDown = kind == .leftMouseDown || kind == .rightMouseDown
            NSEvent.mouseEvent(
                with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: mark, clickCount: 1,
                pressure: isDown ? 1 : 0
            ).map { NSApp.postEvent($0, atStart: false) }
        }
    }

    /// What it is now, to be found by once it has been drawn anew.
    var bearer: KeyHints.Bearer {
        KeyHints.Bearer(kind: view.map { String(describing: type(of: $0)) } ?? "", name: words, home: home)
    }

    /// The row of a list it stands in or is, by the name the list has for that row.
    var home: String? {
        var above: NSView? = view
        while let current = above {
            if let row = current as? NSTableRowView, let table = row.superview as? NSTableView {
                let index = table.row(for: row)
                return index < 0 ? nil : (table.delegate as? any KeyRows)?.nameOfRow(index, of: table)
            }
            above = current.superview
        }
        return nil
    }

    /// What the thing reads or is called.
    var words: String {
        if let called { return called }
        guard let view else { return "" }
        return Self.words(of: view)
    }

    static func words(of view: NSView) -> String {
        name(of: view) ?? String(describing: type(of: view))
    }

    /// What a view says it is, by its title, to VoiceOver, on hover or in the words that stand in it. A
    /// view that says nothing has no name.
    static func name(of view: NSView) -> String? {
        let button = view as? NSButton
        let candidates = [
            button.flatMap(title), view.accessibilityLabel().flatMap { $0 == button?.title ? nil : $0 }, view.toolTip,
            view.superview?.toolTip, (view as? NSTextField)?.stringValue, (view as? NSTextField)?.placeholderString,
            wordsStanding(in: view), button?.accessibilitySubrole() == nil ? nil : button?.accessibilityRoleDescription(),
        ]
        return candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    /// What a button reads, where it reads anything: one that is only a picture, or lies unseen over
    /// something drawn, still has the word every button starts out with.
    private static func title(of button: NSButton) -> String? {
        guard button.imagePosition != .imageOnly, !button.isTransparent else { return button.image?.accessibilityDescription }
        return button.title
    }

    /// What stands written in a view, read on until it could be told from the one under it: two rows of
    /// a kind begin with the same mark and the same word.
    private static func wordsStanding(in view: NSView) -> String {
        var words = ""
        func read(_ view: NSView) {
            for each in view.subviews where !each.isHidden && words.count < 60 {
                guard let label = each as? NSTextField else {
                    read(each)
                    continue
                }
                if !label.stringValue.isEmpty { words += (words.isEmpty ? "" : " ") + label.stringValue.prefix(80) }
            }
        }
        read(view)
        return words
    }
}

/// Finds everything a pointer could press in a window by walking what shows in it. A thing counts when
/// a click on it would really reach it, so whatever lies under a sheet or out of sight is left out.
@MainActor
struct KeyFinder {
    private struct Candidate {
        let view: NSView
        let deed: KeyTarget.Deed
        let frame: NSRect
        var turn: KeyHints.Turn
        var called: String?
    }

    /// What the things are looked for.
    private enum Purpose {
        case letters
        /// For Tab, which comes to what cannot be undone too, and to what has to be scrolled to first.
        case tab
        /// The same in a menu or a popover, where the rows of a list are walked one by one.
        case menu
    }

    private let root: NSView
    private var purpose = Purpose.letters
    private var candidates: [Candidate] = []
    private var known: Set<ObjectIdentifier> = []
    private(set) var revealed: [KeyRevealing] = []

    private init(root: NSView) { self.root = root }

    /// The view that holds everything a window draws, its title bar among it.
    static func root(of window: NSWindow) -> NSView? { window.contentView?.superview ?? window.contentView }

    /// Everything in the window that can be pressed. `reveal` has the views that hide controls until a
    /// pointer rests on them show them first, and gives them back so they can be told to hide them.
    static func look(at window: NSWindow, reveal: Bool = false) -> (targets: [KeyTarget], revealed: [KeyRevealing]) {
        guard let root = root(of: window) else { return ([], []) }
        var finder = KeyFinder(root: root)
        if reveal {
            finder.reveal(in: root)
            if !finder.revealed.isEmpty { root.layoutSubtreeIfNeeded() }
        }
        finder.walk(root, inside: false)
        return (finder.candidates.compactMap(finder.confirmed), finder.revealed)
    }

    /// Everything Tab comes to in a window, in the order it is read, part by part. A sheet inside the
    /// window keeps Tab to itself while it is up.
    static func stops(in window: NSWindow, isMenu: Bool) -> [KeyTarget] {
        guard let root = root(of: window) else { return [] }
        var finder = KeyFinder(root: root)
        finder.purpose = isMenu ? .menu : .tab
        let top = SheetStack.shared.keyOwner?.sheet
        finder.walk(top?.host === window ? top ?? root : root, inside: false)
        return finder.candidates.filter { $0.turn != .frame }.compactMap(finder.confirmed)
    }

    private mutating func reveal(in view: NSView) {
        guard shows(view) else { return }
        if let hiding = view as? KeyRevealing {
            hiding.revealForKeys(true)
            revealed.append(hiding)
        }
        for each in view.subviews { reveal(in: each) }
    }

    private func shows(_ view: NSView) -> Bool {
        guard !view.isHidden, view.alphaValue > 0.05, !(view is KeyOverlay), !(view is NSScroller) else { return false }
        guard (view as? SheetView)?.interactive != false else { return false }
        return !view.seenRect.isEmpty || view.bounds.isEmpty || purpose != .letters && Self.isScrolledAway(view)
    }

    /// Whether a scroll would bring this view into sight.
    private static func isScrolledAway(_ view: NSView) -> Bool {
        guard let scroller = view.enclosingScrollView, let page = scroller.documentView, view !== page else { return false }
        return page.bounds.intersects(view.convert(view.bounds, to: page)) && (!scroller.seenRect.isEmpty || isScrolledAway(scroller))
    }

    /// The part of a view a press could land on: what shows of it, or all of one that has to be scrolled
    /// to.
    private func reach(of view: NSView) -> NSRect {
        let seen = view.seenRect
        return purpose != .letters && (seen.width < Self.least || seen.height < Self.least) ? view.bounds : seen
    }

    /// The parts of a view one after the other: as they were put in for letters, which sort everything
    /// themselves, and as they are read for Tab.
    private func parts(of view: NSView) -> [NSView] {
        guard purpose != .letters, view.subviews.count > 1 else { return view.subviews }
        let frames = view.subviews.map { part in
            let frame = view.convert(part.bounds, from: part)
            return SplitRect(
                x: frame.minX, y: view.isFlipped ? frame.minY : view.bounds.maxY - frame.maxY, width: frame.width,
                height: frame.height)
        }
        return KeySteps.reading(frames).map { view.subviews[$0] }
    }

    private mutating func walk(_ view: NSView, inside: Bool) {
        guard shows(view) else { return }
        let before = candidates.count
        guard look(at: view, inside: inside) else { return }
        let isInside = inside || candidates.count > before
        for each in parts(of: view) { walk(each, inside: isInside) }
    }

    /// Takes in what this view answers a press with, and says whether there can be more inside it.
    private mutating func look(at view: NSView, inside: Bool) -> Bool {
        if view.keyManners?.part == .guarded, purpose == .letters { return false }
        if view is KeyTwin || view.keyManners?.part == .twin { return !(view is NSControl) }
        if let pieced = view as? KeyPieced {
            for piece in pieced.keyPieces {
                let seen = piece.frame.intersection(reach(of: view))
                guard seen.width >= Self.least, seen.height >= Self.least else { continue }
                add(view, .click, seen, turn: .detail, called: piece.words)
            }
            return true
        }
        switch view {
        case let button as NSButton: return look(at: button, inside: inside)
        case let segments as NSSegmentedControl:
            if segments.isEnabled { add(segments) }
        case let text as NSTextView:
            if text.isEditable { add(text, .focus, inside: inside) } else { addLinks(of: text) }
        case let field as NSTextField: return look(at: field, inside: inside)
        case let table as NSTableView: purpose == .tab && Self.takesTheKeyboard(table) ? addList(table) : addRows(of: table)
        case let grid as NSCollectionView: addTiles(of: grid)
        case is NSSwitch: if (view as? NSControl)?.isEnabled == true { add(view, .press, inside: inside) }
        case is NSSlider, is NSStepper, is NSDatePicker:
            if (view as? NSControl)?.isEnabled == true { add(view, .focus, inside: inside) }
        case is WKWebView: add(view, .focus, inside: inside)
        default:
            if view.keyManners?.enter != nil {
                add(view, .focus, inside: inside)
            } else if Self.answersClicks(view) {
                add(view, .click, inside: inside)
            }
            return true
        }
        return false
    }

    private mutating func look(at button: NSButton, inside: Bool) -> Bool {
        guard button.isEnabled, purpose != .letters || !button.hasDestructiveAction else { return false }
        let isFrame = button.window.map { window in
            [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].contains {
                window.standardWindowButton($0) === button
            }
        }
        add(button, Self.readsMouse(button) ? .click : .press, inside: inside, turn: isFrame == true ? .frame : nil)
        return false
    }

    private mutating func look(at field: NSTextField, inside: Bool) -> Bool {
        if field.isEditable {
            if field.isEnabled { add(field, .focus, inside: inside) }
            return false
        }
        if Self.answersClicks(field) { add(field, .click, inside: inside) }
        return false
    }

    private mutating func add(
        _ view: NSView, _ deed: KeyTarget.Deed, inside: Bool, turn: KeyHints.Turn? = nil
    ) {
        add(view, deed, reach(of: view), turn: turn ?? (inside ? .detail : .first), called: nil)
    }

    private mutating func add(
        _ view: NSView, _ deed: KeyTarget.Deed, _ seen: NSRect, turn: KeyHints.Turn, called: String?
    ) {
        var turn = turn
        if turn == .first, let manners = view.keyManners {
            turn = manners.tag != nil ? .keyed : manners.part == .detail ? .detail : .first
        }
        known.insert(ObjectIdentifier(view))
        candidates.append(
            Candidate(view: view, deed: deed, frame: view.convert(seen, to: nil), turn: turn, called: called))
    }

    /// Each segment by itself, where the control says it stands.
    private mutating func add(_ control: NSSegmentedControl) {
        guard let window = control.window else { return }
        let parts = (control.accessibilityChildren() ?? []).flatMap { child in
            ((child as? NSAccessibilityProtocol)?.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityProtocol }
        }
        for index in 0..<control.segmentCount where control.isEnabled(forSegment: index) {
            let frame: NSRect
            if parts.count == control.segmentCount {
                frame = control.convert(window.convertFromScreen(parts[index].accessibilityFrame()), from: nil)
            } else {
                frame = Self.choice(index, of: control)
            }
            let seen = frame.intersection(reach(of: control))
            guard seen.width >= Self.least else { continue }
            add(control, .segment(index), seen, turn: .first, called: Self.words(ofChoice: index, of: control))
        }
    }

    private static func words(ofChoice index: Int, of control: NSSegmentedControl) -> String? {
        let candidates = [
            control.label(forSegment: index), control.toolTip(forSegment: index),
            control.image(forSegment: index)?.accessibilityDescription,
        ]
        return candidates.lazy.compactMap { $0 }.first { !$0.isEmpty }
    }

    /// Where one choice of a row of them stands, by the widths they were given.
    static func choice(_ index: Int, of control: NSSegmentedControl) -> NSRect {
        let given = (0..<control.segmentCount).map { control.width(forSegment: $0) }
        let widths = given.allSatisfy { $0 > 0 } ? given : given.map { _ in 1 }
        guard widths.indices.contains(index) else { return .zero }
        let scale = control.bounds.width / widths.reduce(0, +)
        return NSRect(
            x: widths[..<index].reduce(0, +) * scale, y: 0, width: widths[index] * scale, height: control.bounds.height)
    }

    /// Whether a list takes the keyboard and moves through its own rows with it.
    private static func takesTheKeyboard(_ table: NSTableView) -> Bool {
        table.acceptsFirstResponder && table.selectionHighlightStyle != .none
            && (0..<table.numberOfRows).contains { table.delegate?.tableView?(table, shouldSelectRow: $0) != false }
    }

    /// A list as one place for the keyboard, and what stands in the row chosen in it.
    private mutating func addList(_ table: NSTableView) {
        add(table, .focus, inside: false)
        guard table.selectedRow >= 0, let row = table.rowView(atRow: table.selectedRow, makeIfNecessary: false), shows(row)
        else { return }
        for each in parts(of: row) { walk(each, inside: true) }
    }

    /// The rows in sight, where a press on one does something, and whatever stands in them.
    private mutating func addRows(of table: NSTableView) {
        table.enumerateAvailableRowViews { rowView, row in
            guard shows(rowView) else { return }
            let answers = Self.answers(row, of: table)
            if answers { add(rowView, Self.deed(onRow: row, of: table, by: table.delegate), inside: false) }
            for each in rowView.subviews { walk(each, inside: answers) }
        }
    }

    /// The tiles of a grid in sight, and whatever stands in them or between them.
    private mutating func addTiles(of grid: NSCollectionView) {
        let tiles = Dictionary(
            grid.visibleItems().compactMap { item in grid.indexPath(for: item).map { (ObjectIdentifier(item.view), $0.item) } },
            uniquingKeysWith: { first, _ in first })
        for each in grid.subviews {
            guard let index = tiles[ObjectIdentifier(each)] else {
                walk(each, inside: false)
                continue
            }
            guard shows(each) else { continue }
            let answers = Self.answers(index, of: grid)
            if answers { add(each, Self.deed(onRow: index, of: grid, by: grid.delegate), inside: false) }
            for part in each.subviews { walk(part, inside: answers) }
        }
    }

    /// How a key presses a row: a click on it, or what its list says a key does there.
    private static func deed(onRow row: Int, of list: NSView, by told: Any?) -> KeyTarget.Deed {
        (told as? any KeyRows)?.pressForKey(onRow: row, of: list).map(KeyTarget.Deed.run) ?? .click
    }

    /// Whether a click on this row of a list does something.
    static func answers(_ row: Int, of table: NSTableView) -> Bool {
        if let told = table.delegate as? any KeyRows { return told.answersPress(onRow: row, of: table) }
        return table.delegate?.tableView?(table, isGroupRow: row) != true
            && table.delegate?.tableView?(table, shouldSelectRow: row) != false
            && (table.action != nil || table.doubleAction != nil || table.selectionHighlightStyle != .none)
    }

    static func answers(_ tile: Int, of grid: NSCollectionView) -> Bool {
        (grid.delegate as? any KeyRows)?.answersPress(onRow: tile, of: grid) ?? grid.isSelectable
    }

    /// The links in words that can only be read, each where it begins.
    private mutating func addLinks(of text: NSTextView) {
        guard let storage = text.textStorage, storage.length > 0, let window = text.window else { return }
        let seen = text.seenRect
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { link, range, _ in
            guard let link else { return }
            let onScreen = text.firstRect(forCharacterRange: range, actualRange: nil)
            guard onScreen.width > 0 else { return }
            let frame = text.convert(window.convertFromScreen(onScreen), from: nil).intersection(seen)
            guard frame.width >= Self.least, frame.height >= Self.least else { return }
            add(text, .link(link, range.location), frame, turn: .detail, called: (storage.string as NSString).substring(with: range))
        }
    }

    /// The least of something that has to show for letters on it to point at anything.
    private static let least: CGFloat = 6

    /// The candidate as something to press, when a click on some spot of it would reach it and nothing
    /// that lies on it.
    private func confirmed(_ candidate: Candidate) -> KeyTarget? {
        for point in Self.spots(of: candidate.frame) {
            guard let hit = root.hitTest(point), owner(of: hit) === candidate.view || Self.stands(hit, for: candidate.view)
            else { continue }
            var target = KeyTarget(
                view: candidate.view, deed: candidate.deed, frame: candidate.frame,
                spot: candidate.view.convert(point, from: nil), turn: candidate.turn)
            target.called = candidate.called
            return target
        }
        return purpose == .letters || !Self.isUncovered(candidate.view) ? nil : unseen(candidate)
    }

    /// Whether some of a view is out of sight for no other reason than how far its page is scrolled.
    private static func isUncovered(_ view: NSView) -> Bool {
        let seen = view.seenRect
        guard seen.width < view.bounds.width - 1 || seen.height < view.bounds.height - 1 else { return false }
        return isScrolledAway(view) || view.enclosingScrollView.map { !$0.seenRect.isEmpty } == true
    }

    private func unseen(_ candidate: Candidate) -> KeyTarget {
        var target = KeyTarget(
            view: candidate.view, deed: candidate.deed, frame: candidate.frame,
            spot: candidate.view.convert(NSPoint(x: candidate.frame.midX, y: candidate.frame.midY), from: nil),
            turn: candidate.turn)
        target.called = candidate.called
        return target
    }

    private func owner(of hit: NSView) -> NSView? {
        var view: NSView? = hit
        while let current = view {
            if known.contains(ObjectIdentifier(current)) { return current }
            view = current.superview
        }
        return nil
    }

    /// A button the system makes out of a toolbar's item is pressed through the view that holds it, and
    /// a row of a list through the list wherever nothing in the row stands.
    private static func stands(_ hit: NSView, for view: NSView) -> Bool {
        guard view.superview === hit else { return false }
        if view is NSTableRowView { return hit is NSTableView }
        return view is NSButton && !readsMouse(view) && String(describing: type(of: hit)).hasPrefix("NSToolbar")
    }

    /// Where on something a click is tried: its middle first, then across it.
    private static func spots(of frame: NSRect) -> [NSPoint] {
        [NSPoint(x: frame.midX, y: frame.midY)]
            + [0.5, 0.2, 0.8].flatMap { down in
                [0.08, 0.3, 0.7, 0.92].map { across in
                    NSPoint(x: frame.minX + frame.width * across, y: frame.minY + frame.height * down)
                }
            }
    }

    /// Whether a click on this view does something the view itself is told about.
    static func answersClicks(_ view: NSView) -> Bool {
        if let asked = view as? KeyAnswering { return asked.answersPress }
        return readsMouse(view) || hearsClicks(view)
    }

    /// Whether the app put a gesture on this view that a single click makes. The system keeps some of its
    /// own on its bars and frames, which do nothing for a person.
    static func hearsClicks(_ view: NSView) -> Bool {
        view.gestureRecognizers.contains { gesture in
            guard let click = gesture as? NSClickGestureRecognizer, let told = click.target, let does = click.action
            else { return false }
            return click.isEnabled && click.buttonMask & 1 == 1 && click.numberOfClicksRequired == 1
                && isWrittenHere(does, by: type(of: told as AnyObject))
        }
    }

    /// Whether the app wrote what this kind of view does with the mouse, rather than the system. Read
    /// once for each kind.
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
        while let above = class_getSuperclass(definer),
            class_getInstanceMethod(above, selector).map(method_getImplementation) == written
        {
            definer = above
        }
        guard let image = class_getImageName(definer).map({ String(cString: $0) }) else { return false }
        return !image.hasPrefix("/System/") && !image.hasPrefix("/usr/lib/")
    }
}
