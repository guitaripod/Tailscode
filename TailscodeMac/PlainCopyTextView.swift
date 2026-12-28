import AppKit
import TailscodeCore

/// A text view of words to read, whose Copy takes the words alone. AppKit's own Copy adds the type
/// they are set in as rich text, and a paste into a mail or a document then arrives in the app's
/// fonts and colours.
class PlainCopyTextView: NSTextView {
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string else { return false }
        let text = string as NSString
        let words = selectedRanges.map { text.substring(with: $0.rangeValue) }.joined(separator: "\n")
        return pboard.setString(CopiedWords.plain(words), forType: .string)
    }
}

/// The cell of a label whose words are selected in a `PlainCopyTextView` instead of the window's
/// shared editor, which copies a label that keeps its bold and its links as rich text.
final class PlainCopyCell: NSTextFieldCell {
    private var editor: PlainCopyTextView?

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        if let editor { return editor }
        let made = PlainCopyTextView()
        made.isFieldEditor = true
        editor = made
        return made
    }
}
