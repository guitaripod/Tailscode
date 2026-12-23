import AppKit

/// The place in a sheet where a new key is pressed. It takes the keyboard as a field does, and says so
/// with the same ring; for as long as it has it, every key is there to be written down.
final class KeyWell: NSStackView {
    static let radius = MacTheme.Radius.control

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .centerX
        edgeInsets = NSEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        translatesAutoresizingMaskIntoConstraints = false
        focusRingType = .exterior
        RowKit.ground(
            behind: self, fill: MacTheme.Color.canvasRaised, stroke: MacTheme.Color.separator, radius: Self.radius)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        takesKeyboard()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var hasTheKeyboard: Bool { window?.firstResponder === self }

    func takeTheKeyboard() { window?.makeFirstResponder(self) }

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { takeTheKeyboard() }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius).fill()
    }
}
