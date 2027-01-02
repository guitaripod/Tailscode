import UIKit

/// Keeps the keyboard on the glass while the box written in is taken out of its window and put back into it in
/// another place, as a screen is that moves from a column of the iPad to the stack.
///
/// A box that leaves its window lets go of the keys, and the system takes them off the glass at once, with
/// everything that stood on them left in the air until somebody writes again. A box nobody sees takes them
/// over for that time, with the same words, the same kind of keyboard and the same row on it, so nothing moves.
@MainActor
final class KeyboardKeeper {
    private weak var box: UIView?
    private let stand = UITextView(frame: CGRect(x: 0, y: -100, width: 10, height: 10))

    /// Takes the keys over from whoever is writing in `window`. Nil where nobody is.
    init?(in window: UIWindow?) {
        guard let window, let first = UIResponder.currentFirstResponder as? UIView & UIKeyInput, first.window === window else { return nil }
        box = first
        stand.isAccessibilityElement = false
        stand.tintColor = .clear
        stand.inputAccessoryView = first.inputAccessoryView
        stand.inputView = first.inputView
        stand.inputAssistantItem.leadingBarButtonGroups = first.inputAssistantItem.leadingBarButtonGroups
        stand.inputAssistantItem.trailingBarButtonGroups = first.inputAssistantItem.trailingBarButtonGroups
        copyTraits(of: first)
        UIView.performWithoutAnimation {
            window.addSubview(stand)
            stand.becomeFirstResponder()
        }
    }

    /// Has the same keys come up for the stand-in as for `box`, and the same words suggested over them.
    private func copyTraits(of box: UIView & UIKeyInput) {
        stand.keyboardType = box.keyboardType ?? .default
        stand.returnKeyType = box.returnKeyType ?? .default
        stand.keyboardAppearance = box.keyboardAppearance ?? .default
        stand.autocapitalizationType = box.autocapitalizationType ?? .sentences
        stand.autocorrectionType = box.autocorrectionType ?? .default
        stand.spellCheckingType = box.spellCheckingType ?? .default
        stand.enablesReturnKeyAutomatically = box.enablesReturnKeyAutomatically ?? false
        stand.textContentType = box.textContentType ?? nil
        guard let box = box as? UITextView else { return }
        stand.text = box.text
        stand.selectedRange = box.selectedRange
    }

    /// Gives the keys back to the box, or lets them go where it has not come back into the window.
    func giveBack() {
        UIView.performWithoutAnimation {
            if let box, box.window != nil { box.becomeFirstResponder() }
            stand.resignFirstResponder()
            stand.removeFromSuperview()
        }
    }
}
