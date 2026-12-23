import AppKit

/// The cards a turn waits on. The keys printed on their answers go faint while the keyboard is writing
/// somewhere, where they would only be typed.
@MainActor
final class AnswerStack: FillingStack {
    var keysAreAway = false {
        didSet { if keysAreAway != oldValue { tell(self) } }
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        tell(subview)
    }

    private func tell(_ view: NSView) {
        if let chip = view as? SymbolChip, chip.keyNote != nil { chip.keyNoteIsAway = keysAreAway }
        view.subviews.forEach(tell)
    }
}
