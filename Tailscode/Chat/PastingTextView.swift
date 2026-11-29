import UIKit

/// A text view that is asked about a paste before UIKit takes it. Words stay on UIKit's own path so
/// selection, undo and the system menu behave exactly as they do everywhere else on the phone;
/// pictures and files on the pasteboard are handed to `onPasteThings` as the providers that hold
/// them (`PhoneClipboard`), beside the words when the pasteboard holds both.
final class PastingTextView: UITextView {
    var onPasteThings: (([NSItemProvider]) -> Void)?

    override func paste(_ sender: Any?) {
        let pasteboard = UIPasteboard.general
        guard let onPasteThings, PhoneClipboard.holdsThings(pasteboard) else {
            super.paste(sender)
            return
        }
        let providers = pasteboard.itemProviders
        let things = providers.filter { PhoneClipboard.shape(of: $0) != .words }
        if things.count < providers.count { super.paste(sender) }
        onPasteThings(things)
    }

    /// A pasteboard holding only files (what the Files app copies) offers UIKit nothing it pastes,
    /// so its own answer would hide Paste from the menu.
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), onPasteThings != nil, isEditable,
            PhoneClipboard.holdsThings(UIPasteboard.general)
        {
            return true
        }
        return super.canPerformAction(action, withSender: sender)
    }
}
