import AppKit
import TailscodeCore

/// The buttons of a dialog. The system presses one of them on Return and another on Escape, and says so
/// nowhere, so here each is named after its key like every other control, a new dialog's without being
/// told to.
@MainActor
enum KeyedButtons {
    /// When each window was last gone through.
    private static let looks = NSMapTable<NSWindow, NSNumber>.weakToStrongObjects()
    /// A dialog does not grow a button as often as its caps are looked at.
    private static let pace = 0.25

    /// Names the buttons of the window that has the keyboard, and says how long until it can be gone
    /// through again when that is due.
    static func dress(_ window: NSWindow) -> TimeInterval? {
        guard KeyLayer.shared.hasTheKeyboard(window), let root = KeyFinder.root(of: window) else { return nil }
        let time = ProcessInfo.processInfo.systemUptime
        if let last = looks.object(forKey: window)?.doubleValue, time - last < pace { return pace - (time - last) }
        looks.setObject(NSNumber(value: time), forKey: window)
        find(in: root).forEach(name)
        return nil
    }

    /// Every button in sight that a key presses.
    static func find(in view: NSView) -> [NSButton] {
        guard !view.isHidden else { return [] }
        if let button = view as? NSButton { return button.keyEquivalent.isEmpty ? [] : [button] }
        return view.subviews.flatMap(find)
    }

    /// Names a button of a dialog after its key, unless it says itself what it answers to.
    static func name(_ view: NSView) {
        guard view.keyManners?.tag == nil, view.keyManners?.writesItsKey != true, let button = view as? NSButton,
            !button.keyEquivalent.isEmpty, let window = button.window, window !== KeyLayer.shared.guide?.guidedWindow
        else { return }
        button.wears(key: .equivalent)
    }

    /// What a button's key reads from where the keyboard is now. Nothing while that key means something
    /// else first.
    static func cap(on view: NSView) -> String? {
        guard let button = view as? NSButton, let window = button.window, let written = written(on: button) else { return nil }
        guard button.keyEquivalentModifierMask.isDisjoint(with: held) else { return written }
        switch button.keyEquivalent {
        case "\r": return returnPresses(button, in: window) ? written : nil
        case "\u{1b}": return KeyLayer.escapeLeavesWords(in: window) ? nil : written
        default: return written
        }
    }

    /// The key as a cap has it, whatever it would do now.
    static func written(on view: NSView) -> String? {
        guard let button = view as? NSButton else { return nil }
        let isHeld = !button.keyEquivalentModifierMask.isDisjoint(with: held)
        return button.keyEquivalent == "\u{1b}" && !isHeld ? escape : button.keyCaps?.joined()
    }

    private static let held: NSEvent.ModifierFlags = [.command, .control, .option]
    private static let escape = KeyChord.canonical(keyval: Keymap.escape, state: 0)?.display

    /// Return presses what Tab stands on, starts a new line in a box of several, does what a field says it
    /// does where that says something, and is a page's own while the page has the keyboard.
    private static func returnPresses(_ button: NSButton, in window: NSWindow) -> Bool {
        if let walk = KeyLayer.shared.walk, walk.window === window { return walk.view === button }
        guard let writes = window.firstResponder as? NSTextView, writes.isEditable else { return !KeyLayer.isInAPage(window) }
        return writes.isFieldEditor && (writes.delegate as? NSControl)?.action == nil
    }
}
