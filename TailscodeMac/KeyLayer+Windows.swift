import AppKit
import ObjectiveC
import TailscodeCore

/// Whether a window has words in it that closing it would take along.
@MainActor
final class KeyGuard {
    let hasWords: () -> Bool

    init(_ hasWords: @escaping () -> Bool) { self.hasWords = hasWords }
}

/// The end of a window's chain of responders: what is left of a key once whatever has the keyboard and
/// everything around it had no use for it.
@MainActor
private final class KeyTail: NSResponder {
    weak var window: NSWindow?
    var watch: NSKeyValueObservation?

    override func keyDown(with event: NSEvent) {
        guard let window, KeyLayer.shared.readsLeftover(event, in: window) else { return super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) {
        guard window.map(KeyLayer.shared.escapes) != true else { return }
        nextResponder?.doCommand(by: #selector(cancelOperation(_:)))
    }

    fileprivate static var key: UInt8 = 0
}

/// The keyboard outside the main window: every window, sheet and popover the app opens can be worked
/// without a pointer.
extension KeyLayer {
    func watchWindows() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            let window = (note.object as? NSWindow).map(WeakBox.init)
            MainThread.call {
                window?.value.map {
                    KeyLayer.shared.follow($0)
                    KeyLayer.shared.startsOnTheWayBack($0)
                }
                KeyLayer.shared.refresh()
            }
        }
        center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { _ in
            MainThread.call {
                KeyLayer.shared.leave()
                KeyLayer.shared.letGo()
                KeyLayer.shared.held = []
            }
        }
        watchPopovers()
        center.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: nil, queue: .main) { _ in
            MainThread.call { KeyLayer.shared.scrolls(true) }
        }
        center.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: nil, queue: .main) { _ in
            MainThread.call { KeyLayer.shared.scrolls(false) }
        }
    }

    /// Hands what is left of a window's keys to the layer, once for each window, before the application,
    /// which every window's keys end at. The main window reads its own keys, and a panel for choosing
    /// files belongs to the system.
    func follow(_ window: NSWindow) {
        guard window !== guide?.guidedWindow, !(window is NSSavePanel) else { return }
        var last: NSResponder = window
        if popover(in: window) == nil {
            while let next = last.nextResponder, !(next is KeyTail), next !== guide, next !== NSApp { last = next }
        }
        if let tail = last.nextResponder as? KeyTail, tail.window === window { return }
        let tail = KeyTail()
        tail.window = window
        tail.watch = window.observe(\.firstResponder) { window, _ in
            let window = WeakBox(window)
            MainThread.call { window.value.map { KeyLayer.shared.keyboardMoved(in: $0) } }
        }
        tail.nextResponder = last.nextResponder
        last.nextResponder = tail
        objc_setAssociatedObject(last, &KeyTail.key, tail, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(window, &KeyTail.key, tail, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// A key or a press before anything reads it: whether the layer keeps it.
    func sees(_ event: NSEvent) -> Bool {
        if grips(event) { return true }
        guard event.type == .keyDown else {
            if event.eventNumber != KeyTarget.mark {
                handIsOnKeys = false
                held = []
                stopWalking()
            }
            return false
        }
        handIsOnKeys = true
        guard let window = event.window ?? NSApp.keyWindow, let chord = MacKeys.chord(for: event) else { return false }
        Self.letsLettersGo(window.firstResponder)
        if chord == Self.escape, let popover = popover(over: window) {
            popover.performClose(nil)
            return true
        }
        if chord == Self.escape, !Self.composes(in: window) {
            if guarded.object(forKey: window) != nil { return escapes(from: window) }
            if escapesFromText(in: window) { return true }
            if window !== guide?.guidedWindow, Self.isInAPage(window) { return escapes(from: window) }
        }
        if window === guide?.guidedWindow, guide?.isCovered != true {
            held = []
            return popover(over: window) != nil && asksForHints(chord) && begin(in: window)
        }
        return finishes(chord, in: window) || walks(chord, in: window) || asksForHints(chord) && begin(in: window)
    }

    private static let escape = KeyChord.canonical(keyval: Keymap.escape, state: 0)

    /// A list keeps every letter typed at it, to look for the row that begins with them, even when nobody
    /// ever told it what its rows are called and it can find none. Such a list is made to let them go.
    private static func letsLettersGo(_ holder: NSResponder?) {
        guard let list = holder as? NSTableView, list.allowsTypeSelect,
            list.delegate?.responds(to: #selector(NSTableViewDelegate.tableView(_:typeSelectStringFor:row:))) != true
        else { return }
        list.allowsTypeSelect = false
    }

    /// Escape in a window that has the keyboard itself, none of its controls having it. AppKit keeps that
    /// one key from the end of the chain, so it is read here instead, once every sheet and panel with a
    /// use for it has been asked. A window that says itself what Escape does is left to do it.
    func closes(_ event: NSEvent) -> Bool {
        guard let window = event.window, window !== guide?.guidedWindow, window.firstResponder === window,
            !Self.saysWhatEscapeDoes(window), MacKeys.chord(for: event) == Self.escape
        else { return false }
        return escapes(from: window)
    }

    private static let cancel = #selector(NSResponder.cancelOperation(_:))

    /// Escape with the keyboard in a text of a window of its own. AppKit hands it on until it comes to the
    /// window, which presses its button for that key whatever was being typed, and without one keeps the
    /// key and does nothing. So all that lies along the way is asked here whether it has a use for it, the
    /// window alone left out, and after that it is a step out like any other. What the system puts
    /// together is left to it.
    private func escapesFromText(in window: NSWindow) -> Bool {
        guard window !== guide?.guidedWindow, popover(in: window) == nil, !(window is NSSavePanel), !Self.isAlert(window),
            !Self.saysWhatEscapeDoes(window), let text = window.firstResponder as? NSTextView
        else { return false }
        if text.delegate?.textView?(text, doCommandBy: Self.cancel) == true { return true }
        var next = text.nextResponder
        while let current = next, !(current is KeyTail) {
            if current !== window, current.responds(to: Self.cancel) {
                current.perform(Self.cancel, with: nil)
                return true
            }
            next = current.nextResponder
        }
        return escapes(from: window)
    }

    private static func saysWhatEscapeDoes(_ window: NSWindow) -> Bool {
        func answer(_ kind: AnyClass) -> IMP? { class_getMethodImplementation(kind, cancel) }
        let own = answer(type(of: window))
        return own != answer(NSWindow.self) && own != answer(NSPanel.self)
    }

    /// The key that puts letters up from anywhere, a field included.
    private func asksForHints(_ chord: KeyChord) -> Bool {
        guard let guide else { return false }
        return guide.shortcuts.resolve(chord, context: .insert, pending: [], awaitingApproval: false) == .run(.showHints)
    }

    /// The surface a key pressed in this window is about: the sheet on it, the popover over it, or the
    /// window itself.
    func surface(over window: NSWindow) -> NSWindow {
        window.attachedSheet ?? popover(over: window)?.contentViewController?.view.window ?? window
    }

    /// What is left of a key in a window of its own: Escape steps out, the keys that move through a
    /// conversation move through it, and the app's keys for showing keys work everywhere. One that was typed in a
    /// page is spent, whether the page had a use for it or not.
    func readsLeftover(_ event: NSEvent, in window: NSWindow) -> Bool {
        if Self.isInAPage(window) { return true }
        guard let guide, let chord = MacKeys.chord(for: event) else { return false }
        if popover(in: window) != nil { return reads(chord, inPopover: window) }
        if chord == Self.escape { return escapes(from: window) }
        if nudges(chord, in: window) { return true }
        let resolution = guide.shortcuts.resolve(chord, context: .normal, pending: held, awaitingApproval: false)
        held = []
        switch resolution {
        case .run(let action) where Self.showKeys.contains(action): return shows(action, in: window)
        case .pending(let chords):
            held = chords
            return true
        case .run(.insert):
            guard let field = left.flatMap({ $0.window === window ? $0 : nil }) ?? page(in: window) else { return false }
            window.handKeyboard(to: field)
            return true
        case .run(let action): return moves(action, in: window)
        case .unbound: return false
        }
    }

    private static let showKeys: [KeyAction] = [.showHints, .toggleKeyCaps]

    private func shows(_ action: KeyAction, in window: NSWindow) -> Bool {
        if action == .showHints { return begin(in: window) }
        showCaps(!showsCaps)
        return true
    }

    /// The keys that show keys, over something in a window that leaves the window's other keys unread:
    /// whether this was one of them, or the start of one. Among words being typed none is.
    func showsKeys(_ chord: KeyChord, in window: NSWindow) -> Bool {
        guard let guide, !Self.types(in: window) else { return false }
        let resolution = guide.shortcuts.resolve(chord, context: .normal, pending: held, awaitingApproval: false)
        held = []
        switch resolution {
        case .run(let action) where Self.showKeys.contains(action): return shows(action, in: window)
        case .pending(let chords) where Self.showKeys.contains(where: { guide.shortcuts.leads(chords, to: $0, context: .normal) }):
            held = chords
            return true
        default: return false
        }
    }

    /// The end of a sequence that shows keys, before a window that has a use of its own for the last of
    /// them reads it.
    private func finishes(_ chord: KeyChord, in window: NSWindow) -> Bool {
        guard let guide, !held.isEmpty, !Self.types(in: window),
            case .run(let action) = guide.shortcuts.resolve(chord, context: .normal, pending: held, awaitingApproval: false),
            Self.showKeys.contains(action)
        else { return false }
        held = []
        return shows(action, in: window)
    }

    /// Asks before Escape closes a window that would take what was written in it along.
    func guards(_ window: NSWindow, while hasWords: @escaping () -> Bool) {
        guarded.setObject(KeyGuard(hasWords), forKey: window)
    }

    /// Escape goes one step at a time. It takes the keyboard off a field with words in it, so a hand that
    /// only meant to stop typing loses nothing and the keys work the window; with nothing being typed it
    /// closes the window, and asks first where that would throw words away.
    func escapes(from window: NSWindow) -> Bool {
        held = []
        if let popover = popover(in: window) {
            popover.performClose(nil)
            return true
        }
        if Self.escapeLeavesWords(in: window) {
            left = Self.holder(in: window)
            window.makeFirstResponder(nil)
            return true
        }
        guard window.styleMask.contains(.closable) || window.isSheet, !window.styleMask.contains(.fullScreen) else { return false }
        guard guarded.object(forKey: window)?.hasWords() == true else {
            Self.close(window)
            return true
        }
        MacDialogs.confirm(
            on: window, title: Localized.text("Discard what you wrote?"), body: Localized.text("It has not been saved."),
            confirmLabel: Localized.text("Discard")
        ) { [weak window] in window.map(Self.close) }
        return true
    }

    /// Whether Escape is about the words being typed in a window before it is about the window. A question
    /// the system puts together is over at once, as it is in every other app. What is typed in a page only the
    /// page knows, so it counts as words.
    static func escapeLeavesWords(in window: NSWindow) -> Bool {
        if isInAPage(window) { return true }
        guard let writes = window.firstResponder as? NSTextView, writes.isEditable, !writes.string.isEmpty else { return false }
        return !isAlert(window)
    }

    private static let alert: AnyClass? = NSClassFromString("_NSAlertPanel")

    private static func isAlert(_ window: NSWindow) -> Bool { alert.map(window.isKind) == true }

    private static func close(_ window: NSWindow) {
        if let cancel = cancelButton(of: window) {
            cancel.performClick(nil)
        } else if window.isSheet {
            window.sheetParent?.endSheet(window, returnCode: .cancel)
        } else {
            window.performClose(nil)
        }
    }

    /// The button Escape presses in this window by itself.
    private static func cancelButton(of window: NSWindow) -> NSButton? {
        func find(_ view: NSView) -> NSButton? {
            guard !view.isHidden else { return nil }
            if let button = view as? NSButton { return button.keyEquivalent == "\u{1b}" && button.isEnabled ? button : nil }
            return view.subviews.lazy.compactMap(find).first
        }
        return window.contentView.flatMap(find)
    }

    /// The page a window of its own is there to show. The chats' window has its own keys for the pages in it.
    private func page(in window: NSWindow) -> PageView? {
        window === guide?.guidedWindow ? nil : PageView.shown(in: window.contentView)
    }

    /// Moves through a window that has no keys of its own for it. In a list the line keys go row by row,
    /// as the arrows do, and a page in the window is what there is to move.
    private func moves(_ action: KeyAction, in window: NSWindow) -> Bool {
        if action == .scrollDown || action == .scrollUp, steps(window, by: action == .scrollDown ? 1 : -1) { return true }
        if let move = PageMove(action), let page = page(in: window) {
            page.move(move)
            return true
        }
        switch action {
        case .scrollDown: return scroll(window) { at, _ in at + 60 }
        case .scrollUp: return scroll(window) { at, _ in at - 60 }
        case .halfPageDown: return scroll(window) { at, page in at + page / 2 }
        case .halfPageUp: return scroll(window) { at, page in at - page / 2 }
        case .scrollTop: return scroll(window) { _, _ in 0 }
        case .scrollBottom: return scroll(window) { _, _ in .greatestFiniteMagnitude }
        default: return false
        }
    }

    /// The next row of the list that has the keyboard, over the ones that only head the others.
    private func steps(_ window: NSWindow, by step: Int) -> Bool {
        guard let table = window.firstResponder as? NSTableView, table.numberOfRows > 0 else { return false }
        var row = table.selectedRow + (table.selectedRow < 0 && step < 0 ? table.numberOfRows + 1 : 0) + step
        while (0..<table.numberOfRows).contains(row) {
            if table.delegate?.tableView?(table, shouldSelectRow: row) != false {
                table.selectRowIndexes([row], byExtendingSelection: false)
                table.scrollRowToVisible(row)
                return true
            }
            row += step
        }
        return true
    }

    private func scroll(_ window: NSWindow, to place: (_ at: CGFloat, _ page: CGFloat) -> CGFloat) -> Bool {
        guard let scroller = Self.scroller(in: window), let page = scroller.documentView else { return false }
        let clip = scroller.contentView
        let most = max(0, page.frame.height - clip.bounds.height + scroller.contentInsets.top + scroller.contentInsets.bottom)
        let top = -scroller.contentInsets.top
        let at = page.isFlipped ? clip.bounds.minY - top : most - (clip.bounds.minY + scroller.contentInsets.bottom)
        let next = min(most, max(0, place(at, clip.bounds.height)))
        clip.scroll(
            to: NSPoint(x: clip.bounds.minX, y: page.isFlipped ? next + top : most - next - scroller.contentInsets.bottom))
        scroller.reflectScrolledClipView(clip)
        return true
    }

    /// What there is to scroll: the page around what has the keyboard, or the largest one in the window
    /// that is longer than it shows.
    private static func scroller(in window: NSWindow) -> NSScrollView? {
        if let view = window.firstResponder as? NSView, let around = view.enclosingScrollView, isLong(around) { return around }
        var found: NSScrollView?
        func look(_ view: NSView) {
            guard !view.isHidden else { return }
            if let scroller = view as? NSScrollView, isLong(scroller),
                scroller.bounds.width * scroller.bounds.height > (found.map { $0.bounds.width * $0.bounds.height } ?? 0)
            {
                found = scroller
            }
            view.subviews.forEach(look)
        }
        window.contentView.map(look)
        return found
    }

    private static func isLong(_ scroller: NSScrollView) -> Bool {
        (scroller.documentView?.frame.height ?? 0) > scroller.contentView.bounds.height + 1
    }

    /// The arrows move a slider or a stepper that has the keyboard, which the system only does for a
    /// person with Full Keyboard Access on.
    func nudges(_ chord: KeyChord, in window: NSWindow) -> Bool {
        guard !chord.control, !chord.alt, let control = window.firstResponder as? NSControl, control.isEnabled else { return false }
        let up = chord.keyval == Keymap.up || chord.keyval == Keymap.right
        guard up || chord.keyval == Keymap.down || chord.keyval == Keymap.left else { return false }
        return Self.nudge(control, up: up)
    }

    static func nudge(_ control: NSControl, up: Bool) -> Bool {
        let step: Double
        let range: ClosedRange<Double>
        switch control {
        case let slider as NSSlider:
            range = slider.minValue...max(slider.minValue, slider.maxValue)
            step = Self.step(of: slider)
        case let stepper as NSStepper:
            range = stepper.minValue...max(stepper.minValue, stepper.maxValue)
            step = stepper.increment
        default: return false
        }
        control.doubleValue = min(range.upperBound, max(range.lowerBound, control.doubleValue + (up ? step : -step)))
        control.sendAction(control.action, to: control.target)
        return true
    }

    /// How far one key moves a slider: from mark to mark where it stops at nothing else, by the step it was
    /// given, or by a twentieth of its way.
    private static func step(of slider: NSSlider) -> Double {
        let way = slider.maxValue - slider.minValue
        if slider.numberOfTickMarks > 1, slider.allowsTickMarkValuesOnly { return way / Double(slider.numberOfTickMarks - 1) }
        return slider.altIncrementValue > 0 ? slider.altIncrementValue : way / 20
    }
}
