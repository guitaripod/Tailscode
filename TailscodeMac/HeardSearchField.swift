import AppKit

/// A search field that says its words have changed at the letter that changed them.
///
/// AppKit tells a search field's target a pass of the run loop later, even when asked to tell it at once.
/// A Return or an arrow typed right behind a letter then acts on what the words before it had found, and
/// the late word undoes it. This one says each change once and as it happens, whether a hand typed it or
/// the button cleared it with the keyboard elsewhere. What the app writes into the field is not said back.
@MainActor
final class HeardSearchField: NSSearchField {
    var onWords: (() -> Void)?
    private var known = ""

    init() {
        super.init(frame: .zero)
        sendsWholeSearchString = false
        sendsSearchStringImmediately = true
        target = self
        action = #selector(say)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var stringValue: String {
        didSet { known = stringValue }
    }

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        say()
    }

    @objc private func say() {
        guard known != stringValue else { return }
        known = stringValue
        onWords?()
    }
}
