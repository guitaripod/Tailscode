import AppKit
import TailscodeCore

/// Hover help that also names the key. A control says what it is for in its own words, and the key that
/// does the same goes after them. It is read as a pointer comes onto the control, so it is always the
/// key the person has now.
@MainActor
enum KeyTips {
    /// Where the pointer was, so a pointer that goes on moving over one control asks once.
    private static weak var last: NSView?
    private static var lastWords: String?

    /// Names the keys of whatever wears one under the pointer.
    static func answer(under hit: NSView?) {
        var view = hit
        var depth = 0
        while let current = view, depth < 8 {
            KeyedButtons.name(current)
            if KeyManners.tagged.contains(current) {
                guard current !== last || current.toolTip != lastWords else { return }
                teach(current)
                last = current
                lastWords = current.toolTip
                return
            }
            view = current.superview
            depth += 1
        }
        last = nil
    }

    /// Puts the key after what a control's help says already. A box for words is left alone, because help
    /// over what is being written is in the way.
    static func teach(_ view: NSView) {
        guard let guide = KeyLayer.shared.guide, let manners = view.keyManners, !(view is NSTextView) else { return }
        if let tag = manners.tag {
            let key = guide.keyInHelp(on: view, for: tag)
            let words = view.toolTip ?? view.superview?.toolTip ?? title(of: tag)
            let taught = joined(words, key, after: manners.keysInTips[nil])
            manners.keysInTips[nil] = taught.end
            if view.toolTip != taught.words { view.toolTip = taught.words }
        }
        guard let row = view as? NSSegmentedControl else { return }
        for (index, tag) in manners.choices {
            let taught = joined(
                row.toolTip(forSegment: index) ?? row.label(forSegment: index), guide.keyInHelp(on: view, for: tag),
                after: manners.keysInTips[index])
            manners.keysInTips[index] = taught.end
            if row.toolTip(forSegment: index) != taught.words { row.setToolTip(taught.words, forSegment: index) }
        }
    }

    private static func title(of tag: KeyTag) -> String? {
        guard case .shortcut(let id) = tag else { return nil }
        return ShortcutRegistry.definition(id)?.title
    }

    /// The words with the key at their end, and that end, which is what has to come off again. `last` is
    /// the end they were given before.
    private static func joined(_ words: String?, _ key: String?, after last: String?) -> (words: String?, end: String) {
        var bare = words ?? ""
        if let last, !last.isEmpty, bare.hasSuffix(last) { bare.removeLast(last.count) }
        guard let key, !key.isEmpty else { return (bare.isEmpty ? nil : bare, "") }
        let end = bare.isEmpty ? key : (bare.contains("\n") ? "\n" : "  ") + key
        return (bare + end, end)
    }
}
