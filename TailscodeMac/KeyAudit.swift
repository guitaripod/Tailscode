import AppKit
import TailscodeCore

/// Names what a pointer can press and the letters would miss. It looks at the views themselves, at what
/// their kinds do with a click and at the gestures the app put on them, so a control the layer has not
/// been taught about is found the first time it is on screen.
@MainActor
enum KeyAudit {
    struct Miss: CustomStringConvertible {
        let kind: String
        let view: String
        let words: String
        let frame: NSRect

        @MainActor
        init(_ kind: String, _ view: NSView) {
            self.kind = kind
            self.view = String(describing: type(of: view))
            words = KeyTarget.words(of: view)
            frame = view.convert(view.seenRect, to: nil)
        }

        var description: String {
            String(
                format: "%@ %@ “%@” at %.0f,%.0f %.0fx%.0f", kind, view, String(words.prefix(48)), frame.minX, frame.minY,
                frame.width, frame.height)
        }
    }

    struct Finding {
        /// How many things in the window answer a pointer.
        let answering: Int
        let misses: [Miss]
        /// What shows and would answer, if a click there did not land on something else. Right under a
        /// sheet's backdrop, and a control nobody can press anywhere else.
        var covered: [Miss] = []
        /// What answers and says nothing of what it is, so that VoiceOver has only its kind to read.
        var nameless: [Miss] = []
    }

    static func look(at window: NSWindow) -> Finding {
        guard let root = KeyFinder.root(of: window) else { return Finding(answering: 0, misses: []) }
        let look = KeyFinder.look(at: window, reveal: true)
        defer { look.revealed.forEach { $0.revealForKeys(false) } }
        let targets = Set(look.targets.compactMap { $0.view.map(ObjectIdentifier.init) })
        let stops = Set(tabbed(window).compactMap { $0.view.map(ObjectIdentifier.init) })
        var answering = 0
        var misses: [Miss] = []
        var covered: [Miss] = []
        var nameless: [Miss] = []
        walk(root) { view in
            guard let kind = answer(of: view) else { return }
            guard isReached(view, in: root) else {
                if isFlat(view) { misses.append(Miss("flat " + kind, view)) }
                if view.seenRect.width >= 6, view.seenRect.height >= 6, !isTwin(view) { covered.append(Miss(kind, view)) }
                return
            }
            answering += 1
            if !isTwin(view), !(view is KeyPieced), KeyTarget.name(of: view) == nil { nameless.append(Miss(kind, view)) }
            guard !targets.contains(ObjectIdentifier(view)) else { return }
            if isGuarded(view) ? stops.contains(ObjectIdentifier(view)) : answersWithoutLetters(view) { return }
            misses.append(Miss(kind, view))
        }
        return Finding(answering: answering, misses: misses, covered: covered, nameless: nameless)
    }

    /// Whether a layout left a control no height or no width of its own. It is still drawn, but no click
    /// lands on it.
    private static func isFlat(_ view: NSView) -> Bool {
        guard let control = view as? NSControl else { return false }
        let wants = control.intrinsicContentSize
        return control.bounds.height < 4 && wants.height >= 10 || control.bounds.width < 4 && wants.width >= 10
    }

    /// What Tab comes to in a window. In the main one it goes from pane to pane instead.
    private static func tabbed(_ window: NSWindow) -> [KeyTarget] {
        window.windowController is MainWindowController
            ? [] : KeyFinder.stops(in: window, isMenu: KeyLayer.shared.popover(in: window) != nil)
    }

    /// What cannot be undone, which has no letters and is left to Tab.
    private static func isGuarded(_ view: NSView) -> Bool {
        view.keyManners?.part == .guarded || (view as? NSButton)?.hasDestructiveAction == true
    }

    /// Something beside it does the same, or it says itself that there is nothing to press on it now.
    private static func answersWithoutLetters(_ view: NSView) -> Bool {
        if isTwin(view) { return true }
        if let pieced = view as? KeyPieced { return pieced.keyPieces.allSatisfy { $0.frame.intersection(view.seenRect).width < 6 } }
        return (view as? KeyAnswering)?.answersPress == false
    }

    /// The cross in a search field counts among them, for Escape empties the field.
    private static func isTwin(_ view: NSView) -> Bool {
        view is KeyTwin || view.keyManners?.part == .twin || view is NSButton && isInASearchField(view)
    }

    private static func isInASearchField(_ view: NSView) -> Bool {
        var above = view.superview
        while let current = above {
            if current is NSSearchField { return true }
            above = current.superview
        }
        return false
    }

    private static func walk(_ view: NSView, _ visit: (NSView) -> Void) {
        guard !view.isHidden, view.alphaValue > 0.05, !(view is KeyOverlay), !(view is NSScroller) else { return }
        visit(view)
        view.subviews.forEach { walk($0, visit) }
    }

    /// How this view answers a pointer, or nothing when it does not.
    private static func answer(of view: NSView) -> String? {
        if let control = view as? NSControl, !control.isEnabled { return nil }
        switch view {
        case is NSButton: return "button"
        case is NSSegmentedControl: return "choices"
        case is NSSwitch, is NSSlider, is NSStepper, is NSDatePicker: return "control"
        case let text as NSTextView where text.isEditable: return text.isFieldEditor ? nil : "words"
        case let field as NSTextField where field.isEditable: return "field"
        case let row as NSTableRowView: return answer(of: row)
        default: break
        }
        if let grid = view.superview as? NSCollectionView, let tile = grid.visibleItems().first(where: { $0.view === view }) {
            return grid.indexPath(for: tile).map { KeyFinder.answers($0.item, of: grid) } == true ? "tile" : nil
        }
        if KeyFinder.readsMouse(view) { return "mouse" }
        if KeyFinder.hearsClicks(view) { return "gesture" }
        if let control = view as? NSControl, control.action != nil, !(control is NSTableView) { return "control" }
        return nil
    }

    /// A list that acts on clicks has to say which of its rows do, or the ones nobody can select would
    /// be left out here for the same reason the letters leave them out.
    private static func answer(of row: NSTableRowView) -> String? {
        guard let table = row.superview as? NSTableView, table.row(for: row) >= 0 else { return nil }
        if KeyFinder.answers(table.row(for: row), of: table) { return "row" }
        return table.action != nil && !(table.delegate is any KeyRows) ? "untold row" : nil
    }

    /// Whether a click somewhere on what shows of it lands on it, or on something in it that does not
    /// answer clicks itself.
    private static func isReached(_ view: NSView, in root: NSView) -> Bool {
        let seen = view.convert(view.seenRect, to: nil)
        guard seen.width >= 6, seen.height >= 6 else { return false }
        return (0..<9).contains { across in
            (0..<5).contains { down in
                let point = NSPoint(
                    x: seen.minX + seen.width * (CGFloat(across) + 0.5) / 9, y: seen.minY + seen.height * (CGFloat(down) + 0.5) / 5)
                var hit = root.hitTest(point)
                while let current = hit, current !== view {
                    if answer(of: current) != nil { return false }
                    hit = current.superview
                }
                return hit === view
            }
        }
    }
}
