import AppKit
import TailscodeCore

/// Where the keyboard was when a popover came up.
@MainActor
final class KeyReturn {
    fileprivate private(set) weak var window: NSWindow?
    fileprivate let wasNowhere: Bool
    fileprivate let walk: KeyWalk?

    fileprivate init(_ window: NSWindow, walk: KeyWalk?) {
        self.window = window
        wasNowhere = window.firstResponder === window
        self.walk = walk
    }
}

/// Popovers by key. One a key opened has the keyboard at once, is walked like a menu, and leaves the
/// keyboard where it was.
extension KeyLayer {
    func watchPopovers() {
        let told: [(Notification.Name, @MainActor (KeyLayer, NSPopover) -> Void)] = [
            (NSPopover.willShowNotification, { $0.opens($1) }), (NSPopover.didShowNotification, { $0.opened($1) }),
            (NSPopover.willCloseNotification, { $0.closes($1) }), (NSPopover.didCloseNotification, { $0.closed($1) }),
        ]
        for (name, tell) in told {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                let popover = (note.object as? NSPopover).map(WeakBox.init)
                MainThread.call { popover?.value.map { tell(KeyLayer.shared, $0) } }
            }
        }
    }

    /// Whether a popover comes up because of a key, which then belongs to it: one that a pointer or
    /// nobody asked for leaves the keyboard where it is. What it shows may have to be fetched first, so
    /// one that comes a moment after the key still answers it.
    private func opens(_ popover: NSPopover) {
        popovers.add(popover)
        if let window = NSApp.keyWindow { cameFrom.setObject(KeyReturn(window, walk: walk), forKey: popover) }
        guard handIsOnKeys else { return }
        let isLate = ProcessInfo.processInfo.systemUptime - pressedAt < Self.answersWithin
        if isLate || NSApp.currentEvent?.type == .keyDown || NSApp.currentEvent?.type == .keyUp { askedFor.add(popover) }
    }

    /// How long after a key pressed something a popover still counts as what that key opened.
    private static let answersWithin: TimeInterval = 1.5

    /// A popover with words or a list in it takes the keyboard by itself. One with neither leaves it where
    /// it was, so one that a key opened is given it.
    private func opened(_ popover: NSPopover) {
        guard let window = popover.contentViewController?.view.window else { return }
        follow(window)
        guard askedFor.contains(popover) else { return refresh() }
        askedFor.remove(popover)
        if window.keyboardHolder !== window || window.firstResponder === window {
            lend(window)
            walkOn(.first, in: window)
        }
        refresh()
    }

    /// Gives a popover the keyboard without anything in it being typed in. The system gives it back to
    /// where it was when the popover closes, as long as something in the popover has it until then.
    func lend(_ window: NSWindow) {
        guard let page = popover(in: window)?.contentViewController?.view else { return }
        window.makeFirstResponder(page)
    }

    /// Puts the keyboard back where it was before a popover, ring and all. The system does so for a field
    /// or a list, but a window where the keyboard was nowhere it gives the last field that had it, unless
    /// the popover has let go of it by then.
    private func closes(_ popover: NSPopover) {
        guard let place = cameFrom.object(forKey: popover) else { return }
        cameFrom.removeObject(forKey: popover)
        let own = popover.contentViewController?.view.window
        if walk?.window === own { stopWalking() }
        guard let window = place.window else { return }
        if place.wasNowhere, own != nil, window.keyboardHolder === own { window.makeFirstResponder(nil) }
        if handIsOnKeys, walk == nil, let before = place.walk, before.window === window { walkAgain(before) }
    }

    private func closed(_ popover: NSPopover) {
        popovers.remove(popover)
        refresh()
    }

    /// Whether whoever asks for a popover has only just closed it: the button going down on the control it
    /// came out of takes it away, and coming up asks for it again. A key closes nothing on its way.
    func onlyClosed(at closed: Date?) -> Bool {
        guard !handIsOnKeys, let closed else { return false }
        return Date().timeIntervalSince(closed) < 0.3
    }

    /// The popover a window belongs to, when it is one.
    func popover(in window: NSWindow) -> NSPopover? {
        popovers.allObjects.first { $0.isShown && $0.contentViewController?.view.window === window }
    }

    /// The newest popover open over a window.
    func popover(over window: NSWindow) -> NSPopover? {
        popovers.allObjects.filter { popover in
            guard popover.isShown, let own = popover.contentViewController?.view.window, own !== window else { return false }
            var above = own.parent
            while let current = above {
                if current === window { return true }
                above = current.parent
            }
            return false
        }.max { ($0.contentViewController?.view.window?.windowNumber ?? 0) < ($1.contentViewController?.view.window?.windowNumber ?? 0) }
    }

    /// What a popover makes of a key. Letters that mean nothing to it stop here, so none of them ever acts
    /// on the window behind it.
    func reads(_ chord: KeyChord, inPopover window: NSWindow) -> Bool {
        guard let step = MenuKey(chord) else { return false }
        switch step {
        case .press:
            if let target = walked(in: window) { press(target, menu: chord.shift) }
        case .close: return escapes(from: window)
        case .hints: return begin(in: window)
        case .across:
            let isRight = chord.keyval == Keymap.right
            if let control = walked(in: window)?.view as? NSControl, Self.nudge(control, up: isRight) { return true }
            walkOn(isRight ? .next : .previous, in: window)
        case .nothing: break
        case .first: walkOn(.first, in: window)
        case .last: walkOn(.last, in: window)
        case .next: walkOn(.next, in: window)
        case .previous: walkOn(.previous, in: window)
        case .down: walkOn(.down, in: window)
        case .up: walkOn(.up, in: window)
        }
        return true
    }
}
