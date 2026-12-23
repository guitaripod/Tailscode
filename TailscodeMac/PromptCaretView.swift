import AppKit
import TailscodeCore

/// The caret vim asks for, a block or a line on the character it stands on, drawn over the words
/// because the system's own insertion point is only ever a beam. In a window that is not the one
/// being typed in it is an outline, the way a terminal leaves its own.
@MainActor
final class PromptCaretView: NSView {
    struct Face {
        var shape: VimCaret
        var fill: NSColor
        /// The character under a block, drawn again in the ink that reads on it.
        var character: NSAttributedString?
        /// How far down the cell the character's baseline is.
        var baseline: CGFloat
        /// A model's chip is ringed rather than covered, so it still says which model it is.
        var isRing: Bool
    }

    private var face: Face?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        layer?.zPosition = 10
        isHidden = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        for moved in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved), name: moved, object: window)
        }
    }

    @objc private func keyboardMoved() { needsDisplay = true }

    /// Stands on `cell` as `face` says, or goes away for nothing.
    func show(_ face: Face?, on cell: NSRect = .zero) {
        self.face = face
        isHidden = face == nil
        guard face != nil else { return }
        frame = cell
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let face else { return }
        face.fill.set()
        if face.shape == .underline {
            let thickness = max(2, (bounds.height / 8).rounded())
            NSRect(x: 0, y: bounds.height - thickness, width: bounds.width, height: thickness).fill()
            return
        }
        guard !face.isRing, window?.isKeyWindow != false else {
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 2, yRadius: 2)
            ring.lineWidth = 1.5
            ring.stroke()
            return
        }
        NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2).fill()
        face.character?.draw(with: NSRect(x: 0, y: face.baseline, width: 0, height: 0), options: [])
    }
}
