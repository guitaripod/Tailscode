import AppKit

/// Names the keys of the buttons the system makes out of a toolbar's items. An item without a view of
/// its own gives nothing to hold on to but what it does, and its button comes and goes with the width of
/// the window.
@MainActor
enum ToolbarKeys {
    private struct Known {
        var buttons: [WeakBox<NSView>]
        var at: TimeInterval
    }

    private static var known: [ObjectIdentifier: Known] = [:]
    /// How long a toolbar with a button missing is left alone before it is looked through again.
    private static let patience = 1.0

    /// Names the key of every button `tag` has one for. `buttons` is how many of them there are when all
    /// of them show.
    static func dress(_ window: NSWindow, buttons: Int, tag: (NSButton) -> KeyTag?) {
        let time = ProcessInfo.processInfo.systemUptime
        let id = ObjectIdentifier(window)
        if let known = known[id] {
            let standing = known.buttons.count { $0.value?.window === window }
            if standing == buttons || time - known.at < patience { return }
        }
        var found: [WeakBox<NSView>] = []
        look(through: window) { view in
            guard let button = view as? NSButton, let key = tag(button) else { return }
            button.wears(key: key)
            found.append(WeakBox(button))
        }
        known[id] = Known(buttons: found, at: time)
    }

    /// The button that wears a shortcut, while the toolbar has room for it.
    static func button(_ shortcut: String, in window: NSWindow) -> NSButton? {
        var found: NSButton?
        look(through: window) { view in
            guard found == nil, view.keyManners?.tag == .shortcut(shortcut), !view.isHiddenOrHasHiddenAncestor else { return }
            found = view as? NSButton
        }
        return found
    }

    /// Everything in the window's title bar, and nothing of what stands under it.
    private static func look(through window: NSWindow, _ each: (NSView) -> Void) {
        guard let content = window.contentView, let frame = content.superview else { return }
        func walk(_ view: NSView) {
            guard view !== content else { return }
            each(view)
            view.subviews.forEach(walk)
        }
        walk(frame)
    }
}
