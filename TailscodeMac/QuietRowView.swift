import AppKit

/// A row of a list whose words wear colours of their own. The bright selection a list with the keyboard
/// would get drowns them, so this one keeps the quiet grey it has without, and says that the keyboard is
/// on it by an edge around it.
@MainActor
class QuietRowView: NSTableRowView {
    private var listHasTheKeyboard = false {
        didSet { if listHasTheKeyboard != oldValue { showEdge() } }
    }
    private var edge: QuietRowEdge?

    override var isEmphasized: Bool {
        get { false }
        set { listHasTheKeyboard = newValue }
    }

    override var isSelected: Bool {
        didSet { showEdge() }
    }

    private func showEdge() {
        let shows = isSelected && listHasTheKeyboard
        guard shows || edge != nil else { return }
        let edge = edge ?? QuietRowEdge()
        self.edge = edge
        if edge.superview !== self {
            edge.frame = bounds.insetBy(dx: 10, dy: 0)
            edge.autoresizingMask = [.width, .height]
            addSubview(edge)
        }
        edge.isHidden = !shows
    }
}

/// A row of a list worked from the field above it, which keeps the keyboard. The grey such a list would
/// get for the row the arrows are on puts its smaller words out of sight, so it is tinted instead, as the
/// other lists under a field are.
@MainActor
final class TintedRowView: NSTableRowView {
    private var listHasTheKeyboard = false {
        didSet { if listHasTheKeyboard != oldValue { needsDisplay = true } }
    }

    override var isEmphasized: Bool {
        get { false }
        set { listHasTheKeyboard = newValue }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        MacTheme.Color.accent.withAlphaComponent(listHasTheKeyboard ? 0.3 : 0.18).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }
}

/// The line around the row the arrows stand on.
private final class QuietRowEdge: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 2
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.borderColor = MacTheme.Color.accent.cgColor }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
