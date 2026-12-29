import AppKit
import TailscodeCore

/// The mark of a chat that waits for memory: an hourglass whose sand runs out and which then turns
/// over while the chat will go on by itself, and which stands still once it will not, or when the
/// desk asks for less movement. It says nothing to VoiceOver, because the row or heading it stands
/// in says the same thing in words.
@MainActor
final class HourglassView: NSView {
    private let mark = HourglassLayers()
    private let side: CGFloat

    /// Whether the sand runs.
    var runs = false {
        didSet {
            guard runs != oldValue else { return }
            settle()
        }
    }

    var color: NSColor = MacTheme.Color.label {
        didSet { ink() }
    }

    /// Whether anything is moving, for a harness that proves a settled mark holds still.
    var isRunning: Bool { mark.isRunning }

    init(side: CGFloat) {
        self.side = side
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.addSublayer(mark.layer)
        setAccessibilityElement(false)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        mark.stand(side: side)
        ink()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(settle),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize { NSSize(width: side, height: side) }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        mark.stand(side: min(bounds.width, bounds.height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mark.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
        settle()
    }

    /// The render server drops a layer's animations when it leaves its window, so they are laid
    /// again on the way back.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ink()
        settle()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        ink()
    }

    @objc private func settle() {
        runs && window != nil ? mark.run() : mark.hold()
    }

    private func ink() {
        effectiveAppearance.performAsCurrentDrawingAppearance { mark.tint(color.cgColor) }
    }
}
