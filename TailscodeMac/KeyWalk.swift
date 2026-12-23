import AppKit
import TailscodeCore
import WebKit

/// Where the keyboard is among the controls of a window, which the system gives no such place unless
/// Full Keyboard Access is on.
@MainActor
struct KeyWalk {
    weak var window: NSWindow?
    weak var view: NSView?
    /// The part of the view it stands on, in the view's own coordinates, for one that holds several.
    var part: NSRect?
    /// Its place in the order Tab goes, so that when the view goes away the walk goes on from there.
    var place: Int

    func isOn(_ target: KeyTarget) -> Bool {
        guard let view, target.view === view else { return false }
        return part.map { Self.isSame(view.convert($0, to: nil), target.frame) } ?? true
    }

    /// Where it is in its window now, as much of it as shows.
    var seen: NSRect? {
        guard let view, let window, view.window === window, !view.isHiddenOrHasHiddenAncestor else { return nil }
        let seen = view.seenRect.intersection(part ?? view.bounds)
        return seen.width >= 4 && seen.height >= 4 ? view.convert(seen, to: nil) : nil
    }

    static func isSame(_ one: NSRect, _ other: NSRect) -> Bool {
        abs(one.minX - other.minX) < 1 && abs(one.minY - other.minY) < 1
    }
}

/// Tab and the arrows among the controls of a window, a sheet, a question or a popover. The Mac moves the
/// keyboard only between fields and lists until a person turns Full Keyboard Access on for the whole
/// system; with it on, all of this is the system's.
extension KeyLayer {
    /// Whether a key moved the keyboard to another control of a window, or worked the one it is on.
    func walks(_ chord: KeyChord, in window: NSWindow) -> Bool {
        guard !NSApp.isFullKeyboardAccessEnabled, !(window is NSSavePanel), !chord.alt, !Self.composes(in: window)
        else { return false }
        if popover(in: window) != nil { return tabs(chord, inPopover: window) || presses(chord, inPopover: window) }
        if chord.keyval == Keymap.tab { return tabs(back: chord.shift, past: chord.control, in: window) }
        guard !chord.control, !Self.types(in: window), let target = walked(in: window), let view = target.view else { return false }
        if chord.keyval == Keymap.enter || chord.keyval == 0x20 {
            guard window.firstResponder !== view else { return false }
            press(target, menu: chord.shift)
            return true
        }
        guard let way = Self.way(of: chord) else { return false }
        if let control = view as? NSControl, Self.nudge(control, up: way == .right || way == .up) { return true }
        guard window.firstResponder !== view else { return false }
        return walkOn(way, in: window, wraps: false)
    }

    /// What a key is for while the walk stands on something in a window: the thing itself for the keys that
    /// press it, the window for those that go on from it. Nil for a key that is as free as it ever was.
    func takes(_ chord: KeyChord, in window: NSWindow) -> AnyObject? {
        guard let walk, walk.window === window, !chord.control, !chord.alt else { return nil }
        if chord.keyval == Keymap.enter { return walk.view ?? window }
        guard !Self.types(in: window) else { return nil }
        if chord.keyval == 0x20 { return walk.view ?? window }
        return Self.way(of: chord) == nil ? nil : window
    }

    /// Tab in a popover, out of the words in it as well, which the system would keep to its fields.
    private func tabs(_ chord: KeyChord, inPopover window: NSWindow) -> Bool {
        guard chord.keyval == Keymap.tab, !chord.control, !Self.usesTab(window) else { return false }
        return walkOn(chord.shift ? .previous : .next, in: window)
    }

    /// Return in a popover is for what the keyboard stands on there. The popover's window would press its
    /// own button for that key instead, wherever the keyboard was.
    private func presses(_ chord: KeyChord, inPopover window: NSWindow) -> Bool {
        guard chord.keyval == Keymap.enter, !chord.control, !Self.types(in: window), let target = walked(in: window),
            window.firstResponder !== target.view
        else { return false }
        press(target, menu: chord.shift)
        return true
    }

    /// Where an arrow, or the letter that stands for one, points. The two letters that point sideways do
    /// not in a window: beside a question's buttons one of them would be taken for an answer.
    private static func way(of chord: KeyChord) -> KeySteps.Way? {
        switch chord.keyval {
        case Keymap.left: return .left
        case Keymap.right: return .right
        default: break
        }
        switch MenuKey(chord) {
        case .down: return .down
        case .up: return .up
        default: return nil
        }
    }

    /// Tab goes from field to field, as it always does on a Mac, after the last one on to everything
    /// else, and last to what the fields passed over. With Control it goes to the very next thing, from
    /// words being typed and wherever Tab alone is taken for something else.
    private func tabs(back: Bool, past: Bool, in window: NSWindow) -> Bool {
        guard !Self.usesTab(window, past: past) else { return false }
        let stops = stops(in: window)
        guard !stops.isEmpty else { return false }
        if past, !Self.types(in: window), walk?.window !== window, !Self.usesTab(window) { return false }
        guard !past, case .on(let here) = standing(among: stops, in: window), stops.count > 1 else {
            return walkOn(back ? .previous : .next, in: window)
        }
        let round = KeySteps.round(stops.count) { Self.field(after: $0, among: stops) }
        guard let place = round.firstIndex(of: here) else { return false }
        let next = round[(place + (back ? round.count - 1 : 1)) % round.count]
        stand(on: stops[next], at: next, in: window)
        return true
    }

    /// The field or list that words lead to, by the order their window put them in where it did. Nothing
    /// after the last one, nor for anything that is not written in.
    private static func field(after here: Int, among stops: [KeyTarget]) -> Int? {
        guard let field = stops[here].view, isWords(field) else { return nil }
        if let told = field.nextValidKeyView, isWords(told) || told is NSTableView,
            let there = stops.firstIndex(where: { $0.view === told }), there > here
        {
            return there
        }
        return stops.indices.first { $0 > here && (isWords(stops[$0].view) || stops[$0].view is NSTableView) }
    }

    private static func isWords(_ view: NSView?) -> Bool {
        (view as? NSTextField)?.isEditable == true || (view as? NSTextView)?.isEditable == true
    }

    /// Whether Tab means something of its own there: around what has the keyboard, or to something in the
    /// window that wears it. With Control it is spare wherever only the second is so.
    static func usesTab(_ window: NSWindow, past: Bool = false) -> Bool {
        if !past, window.firstResponder is WKWebView { return true }
        var view = window.firstResponder as? NSView
        while let current = view {
            if current.keyManners?.keepsTab == true { return true }
            view = current.superview
        }
        return !past && KeyManners.tagged.allObjects.contains { view in
            guard view.window === window, case .key(let key) = view.keyManners?.tag else { return false }
            return key.chord.keyval == Keymap.tab
        }
    }

    /// Whether something in a window is being typed into: a text, or a page, which may have a field of its own
    /// under the keyboard and says nothing of it.
    static func types(in window: NSWindow) -> Bool {
        window.firstResponder is WKWebView || (window.firstResponder as? NSText)?.isEditable == true
    }

    /// Whether a page of one of the app's own windows has the keyboard. What a page shows over the whole screen is
    /// in a window of the system's, which Escape leaves by itself.
    static func isInAPage(_ window: NSWindow) -> Bool { window is PageWindow && window.firstResponder is PageView }

    /// Whether a sign is being put together out of several keys, one of which is Escape.
    static func composes(in window: NSWindow) -> Bool {
        (window.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    private func stops(in window: NSWindow) -> [KeyTarget] {
        KeyFinder.stops(in: window, isMenu: popover(in: window) != nil)
    }

    /// What the walk stands on in this window, as it is now.
    func walked(in window: NSWindow) -> KeyTarget? {
        guard let walk, walk.window === window else { return nil }
        let stops = stops(in: window)
        return stops.first(where: walk.isOn) ?? stops.first { $0.view === walk.view }
    }

    /// Moves the keyboard among everything in the window. Whether there was anything that way.
    @discardableResult
    func walkOn(_ way: KeySteps.Way, in window: NSWindow, wraps: Bool = true) -> Bool {
        guard let overlay = KeyOverlay.over(window) else { return false }
        let stops = stops(in: window)
        let frames = stops.map { overlay.place($0.frame) }
        let next: Int?
        switch standing(among: stops, in: window) {
        case .on(let here): next = KeySteps.step(way, from: here, among: frames, wraps: wraps)
        case .gone(let place) where way == .next && place < stops.count: next = place
        case .gone(let place): next = KeySteps.step(way, from: min(place, stops.count), among: frames, wraps: wraps)
        case .nowhere: next = KeySteps.step(way, from: nil, among: frames, wraps: wraps)
        }
        guard let next else { return false }
        stand(on: stops[next], at: next, in: window, enters: way == .next || way == .previous || popover(in: window) == nil)
        return true
    }

    /// Tab came to the end of a page in a window of its own and goes on among the window's controls. Whether there
    /// was anywhere to go: in the window with the chats, and with Full Keyboard Access on, that is the system's to say.
    func goesOn(from window: NSWindow, back: Bool) -> Bool {
        guard !NSApp.isFullKeyboardAccessEnabled, window !== guide?.guidedWindow else { return false }
        return walkOn(back ? .previous : .next, in: window)
    }

    private enum Standing {
        case on(Int)
        /// What it stood on is not there any more; this was its place.
        case gone(Int)
        case nowhere
    }

    private func standing(among stops: [KeyTarget], in window: NSWindow) -> Standing {
        if let walk, walk.window === window {
            return stops.firstIndex(where: walk.isOn).map(Standing.on)
                ?? stops.firstIndex { $0.view === walk.view }.map(Standing.on) ?? .gone(walk.place)
        }
        guard let holder = Self.holder(in: window) ?? (left?.window === window ? left : nil) else { return .nowhere }
        let here = stops.firstIndex { $0.view === holder } ?? stops.lastIndex { $0.view.map(holder.isDescendant(of:)) == true }
        return here.map(Standing.on) ?? .nowhere
    }

    /// What has the keyboard in a window: the field rather than the text the system edits it in.
    static func holder(in window: NSWindow) -> NSView? {
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor { return editor.delegate as? NSView }
        return window.firstResponder as? NSView
    }

    /// Puts the keyboard on something. `enters` is whether words to write in are written in at once, or
    /// only stood on, so that the letters which walk a popover go on walking it.
    private func stand(on target: KeyTarget, at place: Int, in window: NSWindow, enters: Bool = true) {
        guard let view = target.view else { return }
        view.scrollToVisible(view.convert(target.frame, from: nil))
        window.contentView?.layoutSubtreeIfNeeded()
        let isMoved = view is NSSlider || view is NSStepper
        if enters, case .focus = target.deed, !isMoved {
            stopWalking()
            target.press(menu: false)
            return
        }
        if Self.types(in: window) { left = Self.holder(in: window) }
        if popover(in: window) == nil {
            window.makeFirstResponder(isMoved ? view : nil)
        } else if Self.types(in: window) {
            lend(window)
        }
        let whole = view.convert(view.bounds, to: nil)
        let part = target.frame.isEmpty || view.convert(view.seenRect, to: nil) == target.frame || whole == target.frame
            ? nil : view.convert(target.frame, from: nil)
        walk = KeyWalk(window: window, view: view, part: part, place: place)
        followRing()
        NSAccessibility.post(element: view, notification: .focusedUIElementChanged)
    }

    /// Goes back to a place the walk was at before.
    func walkAgain(_ before: KeyWalk) {
        walk = before
        followRing()
    }

    func stopWalking() {
        guard let walk else { return }
        self.walk = nil
        ringWatch.map { CFRunLoopRemoveObserver(CFRunLoopGetMain(), $0, .commonModes) }
        ringWatch = nil
        walk.window.flatMap(KeyOverlay.known)?.circle(nil)
    }

    /// Keeps the ring on what it is around, wherever a scroll or a new layout takes it, for as long as
    /// there is one.
    private func followRing() {
        ringMoves()
        guard ringWatch == nil else { return }
        ringWatch = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, true, 0
        ) { _, _ in
            MainThread.call { KeyLayer.shared.ringMoves() }
        }
        ringWatch.map { CFRunLoopAddObserver(CFRunLoopGetMain(), $0, .commonModes) }
    }

    private func ringMoves() {
        guard let walk, let window = walk.window else { return stopWalking() }
        KeyOverlay.over(window)?.circle(walk.seen)
    }

    /// The keyboard went to something in a window that is not what the walk stands on, so it stands
    /// nowhere now.
    func keyboardMoved(in window: NSWindow) {
        guard let walk, walk.window === window, popover(in: window) == nil, let now = window.firstResponder,
            now !== window, now !== walk.view
        else { return }
        stopWalking()
    }

    /// A question about something that cannot be undone leaves Return without an answer. One that a key
    /// brought up starts on the way back, so whatever is pressed next is never what goes through with it.
    func startsOnTheWayBack(_ window: NSWindow) {
        guard handIsOnKeys, !NSApp.isFullKeyboardAccessEnabled, window.isSheet || NSApp.modalWindow === window,
            window.firstResponder === window, walk?.window !== window
        else { return }
        let stops = stops(in: window)
        guard stops.contains(where: { ($0.view as? NSButton)?.hasDestructiveAction == true }),
            !stops.contains(where: { ($0.view as? NSButton)?.keyEquivalent == "\r" }),
            let back = stops.firstIndex(where: { ($0.view as? NSButton)?.keyEquivalent == "\u{1b}" })
        else { return }
        stand(on: stops[back], at: back, in: window)
    }
}
