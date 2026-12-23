import AppKit
import TailscodeCore

/// The keys of the menu bar as the lists and the controls write them. They are held with Command, which
/// the table of keys a person can change never speaks of.
extension MainMenu {
    /// The caps of the Command key that does what a shortcut does, or nothing when the menu bar has none
    /// for it.
    static func heldCaps(for id: String) -> [String]? {
        if known.isEmpty, let bar = NSApp.mainMenu {
            for (id, action) in shortcuts { known[id] = first(action, in: bar)?.keyCaps }
        }
        return known[id]
    }

    /// The same as one cap holds it: `⌃⌘S`.
    static func heldKey(for id: String) -> String? { heldCaps(for: id)?.joined() }

    private static var known: [String: [String]] = [:]

    private static func first(_ action: Selector, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.action == action, item.keyEquivalentModifierMask.contains(.command), !item.keyEquivalent.isEmpty {
                return item
            }
            if let found = item.submenu.flatMap({ first(action, in: $0) }) { return found }
        }
        return nil
    }
}

/// Something the system presses by a key of its own.
@MainActor
protocol KeyEquivalent {
    var keyEquivalent: String { get }
    var keyEquivalentModifierMask: NSEvent.ModifierFlags { get }
}

extension NSMenuItem: KeyEquivalent {}
extension NSButton: KeyEquivalent {}

extension KeyEquivalent {
    /// The caps of its key, one for each key held and the last for the one pressed.
    var keyCaps: [String]? {
        guard let key = keyEquivalent.unicodeScalars.first else { return nil }
        let held = keyEquivalentModifierMask
        let isCapital = keyEquivalent != keyEquivalent.lowercased()
        var caps: [String] = []
        if held.contains(.control) { caps.append("⌃") }
        if held.contains(.option) { caps.append("⌥") }
        if held.contains(.shift) || isCapital { caps.append("⇧") }
        if held.contains(.command) { caps.append("⌘") }
        caps.append(printed[key.value] ?? keyEquivalent.uppercased())
        return caps
    }
}

private let printed: [UInt32: String] = [
    0x08: "⌫", 0x7F: "⌫", 0x09: "⇥", 0x0D: "↩", 0x1B: "⎋", 0x20: "Space", 0xF700: "↑", 0xF701: "↓", 0xF702: "←",
    0xF703: "→",
]
