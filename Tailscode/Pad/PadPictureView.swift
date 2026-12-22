import TailscodeCore
import UIKit

/// The controller in hand as a picture, with what is being pressed lit and the sticks where they are pushed.
final class PadPictureView: UIView {
    private var painter = PadPicturePainter(.xbox)
    private var pad: PadIdentity?
    private var shown: PadSnapshot?
    private var link: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .image
        registerForTraitChanges([ThemeIdentityTrait.self, UITraitUserInterfaceStyle.self]) { (view: PadPictureView, _: UITraitCollection) in
            view.setNeedsDisplay()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ pad: PadIdentity?) {
        self.pad = pad
        painter = PadPicturePainter(pad?.kind ?? .xbox)
        alpha = pad == nil ? 0.45 : 1
        accessibilityLabel = pad?.name ?? PadWords.none
        invalidateIntrinsicContentSize()
        setNeedsDisplay()
    }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: painter.height(at: Self.width)) }
    static let width: CGFloat = 300

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let link = CADisplayLink(target: PadPictureBeat(self), selector: #selector(PadPictureBeat.beat))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func look() {
        let now = pad == nil ? PadSnapshot(time: 0) : PadHub.shared.latest
        if let shown, shown.down == now.down, shown.l2 == now.l2, shown.r2 == now.r2, shown.left == now.left, shown.right == now.right { return }
        shown = now
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let width = min(bounds.width, Self.width)
        let place = CGRect(x: (bounds.width - width) / 2, y: 0, width: width, height: bounds.height).insetBy(dx: 2, dy: 0)
        let colours = PadPicturePainter.Colours(
            body: resolved(Theme.Color.secondaryLabel.withAlphaComponent(0.12)), rim: resolved(Theme.Color.separator), part: resolved(Theme.Color.secondaryLabel.withAlphaComponent(0.32)),
            ink: resolved(Theme.Color.label), lit: resolved(Theme.Color.accent), litInk: resolved(Theme.Color.background),
            screen: resolved(Theme.Color.secondaryLabel.withAlphaComponent(0.14)))
        painter.paint(shown ?? PadSnapshot(time: 0), has: pad?.buttons ?? PadIdentity.usual, in: place, colours, on: context)
    }

    private func resolved(_ color: UIColor) -> CGColor { color.resolvedColor(with: traitCollection).cgColor }
}

/// A display link keeps what it calls, so it is given this and not the view.
private final class PadPictureBeat: NSObject {
    private weak var view: PadPictureView?

    init(_ view: PadPictureView) { self.view = view }

    @MainActor @objc func beat() { view?.look() }
}
