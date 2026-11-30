import UIKit

extension ComposerView {
    func clear() {
        textView.text = ""
        textViewDidChange(textView)
        resyncKeyboard()
    }

    /// Where the caret stands, in UTF-16 offsets.
    var caretOffset: Int { textView.selectedRange.location }

    /// Rewrites one stretch of the draft and leaves the caret after it, through the text view's
    /// own replace so the change can be undone like a typed one.
    func replace(_ range: Range<Int>, with text: String) {
        guard
            let start = textView.position(from: textView.beginningOfDocument, offset: range.lowerBound),
            let end = textView.position(from: start, offset: range.count),
            let span = textView.textRange(from: start, to: end)
        else { return }
        textView.replace(span, withText: text)
        textViewDidChange(textView)
        resyncKeyboard()
    }

    /// The system's own Scan Text, aimed at this box, where the phone can read text through its
    /// camera: an error on another screen is typed by pointing at it.
    func scanTextAction() -> UIMenuElement? {
        guard textView.canPerformAction(#selector(UIResponder.captureTextFromCamera(_:)), withSender: nil)
        else { return nil }
        return UIAction.captureTextFromCamera(responder: textView, identifier: nil)
    }

    func insertQuote(_ text: String) {
        let quoted = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { "> \($0)" }.joined(separator: "\n")
        let existing = textView.text ?? ""
        textView.text = existing.isEmpty ? "\(quoted)\n\n" : "\(existing)\n\(quoted)\n\n"
        textViewDidChange(textView)
        resyncKeyboard()
        textView.becomeFirstResponder()
    }

    func setDraft(_ text: String, focus: Bool = true, cursorAtEnd: Bool = false) {
        textView.text = text
        if cursorAtEnd {
            textView.selectedTextRange = textView.textRange(
                from: textView.endOfDocument, to: textView.endOfDocument)
        }
        textViewDidChange(textView)
        resyncKeyboard()
        if focus { textView.becomeFirstResponder() }
    }

    func deleteSelection() {
        if let selection = textView.selectedTextRange, !selection.isEmpty {
            textView.replace(selection, withText: "")
            textViewDidChange(textView)
            resyncKeyboard()
        }
    }

    func insertText(_ text: String) {
        if let selection = textView.selectedTextRange {
            textView.replace(selection, withText: text)
        } else {
            textView.text = (textView.text ?? "") + text
        }
        textViewDidChange(textView)
        resyncKeyboard()
    }

    func appendPath(_ path: String) {
        let existing = textView.text ?? ""
        let sep = existing.isEmpty || existing.hasSuffix(" ") ? "" : " "
        textView.text = existing + sep + path
        textViewDidChange(textView)
        resyncKeyboard()
        textView.becomeFirstResponder()
    }
}
