import AppKit
import TailscodeCore

/// The controller in hand as a picture, with what is being pressed lit and the sticks where they are pushed.
@MainActor
final class PadPictureView: NSView {
    private var painter = PadPicturePainter(.xbox)
    private var pad: PadIdentity?
    private var shown: PadSnapshot?
    private var link: CADisplayLink?
    static let width: CGFloat = 340

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setContentHuggingPriority(.required, for: .vertical)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ pad: PadIdentity?) {
        self.pad = pad
        painter = PadPicturePainter(pad?.kind ?? .xbox)
        alphaValue = pad == nil ? 0.45 : 1
        setAccessibilityLabel(pad?.name ?? PadWords.none)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: painter.height(at: Self.width)) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let link = displayLink(target: PadPictureBeat(self), selector: #selector(PadPictureBeat.beat))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func look() {
        let now = pad == nil ? PadSnapshot(time: 0) : PadHub.shared.latest
        if let shown, shown.down == now.down, shown.l2 == now.l2, shown.r2 == now.r2, shown.left == now.left, shown.right == now.right { return }
        shown = now
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let width = min(bounds.width, Self.width)
        let place = CGRect(x: (bounds.width - width) / 2, y: 0, width: width, height: bounds.height).insetBy(dx: 2, dy: 0)
        let quiet = MacTheme.Color.secondaryLabel
        let colours = PadPicturePainter.Colours(
            body: quiet.withAlphaComponent(0.12).cgColor, rim: MacTheme.Color.separator.cgColor, part: quiet.withAlphaComponent(0.32).cgColor,
            ink: MacTheme.Color.label.cgColor, lit: MacTheme.Color.accent.cgColor, litInk: MacTheme.Color.canvas.cgColor,
            screen: quiet.withAlphaComponent(0.14).cgColor)
        painter.paint(shown ?? PadSnapshot(time: 0), has: pad?.buttons ?? PadIdentity.usual, in: place, colours, on: context)
    }
}

/// A display link keeps what it calls, so it is given this and not the view.
private final class PadPictureBeat: NSObject {
    private weak var view: PadPictureView?

    init(_ view: PadPictureView) { self.view = view }

    @MainActor @objc func beat() { view?.look() }
}
