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

    /// Words selected in an answer keep the system's own menu, with Look Up, Translate and Services
    /// in it, under what the answer offers.
    override func menu(for event: NSEvent) -> NSMenu? {
        let chosen = (string as NSString).substring(with: selectedRange())
        let own = super.menu(for: event)
        guard let answer = label?.answerMenu(for: event, selection: chosen) else { return own }
        guard let own else { return answer }
        answer.addItem(.separator())
        for item in own.items {
            own.removeItem(item)
            answer.addItem(item)
        }
        return answer
    }

    /// The label whose words this edits, when it is a label's editor and not a page of its own.
    private var label: RowKit.PaintedLabel? {
        var up = superview
        while let view = up {
            if let label = view as? RowKit.PaintedLabel { return label }
            up = view.superview
        }
        return nil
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
