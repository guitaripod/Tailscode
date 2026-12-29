import TailscodeCore
import UIKit

/// The mark of a chat that waits for memory: an hourglass whose sand runs out and which then turns
/// over while the chat will go on by itself, and which stands still once it will not, or when less
/// movement is asked for. It says nothing to a screen reader, because the row or heading it stands
/// in says the same thing in words.
@MainActor
final class HourglassView: UIView {
    private let mark = HourglassLayers()
    private let side: CGFloat

    /// Whether the sand runs.
    var runs = false {
        didSet {
            guard runs != oldValue else { return }
            settle()
        }
    }

    var color: UIColor = .label {
        didSet {
            guard color != oldValue else { return }
            ink()
        }
    }

    init(side: CGFloat) {
        self.side = side
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        translatesAutoresizingMaskIntoConstraints = false
        layer.addSublayer(mark.layer)
        mark.stand(side: side)
        ink()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: HourglassView, _) in
            view.ink()
        }
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(settle), name: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(settle), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: side, height: side) }

    override func layoutSubviews() {
        super.layoutSubviews()
        mark.stand(side: bounds.width)
        mark.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        if runs, window != nil { mark.run() }
    }

    /// The render server drops a layer's animations when it leaves its window, so they are laid
    /// again on the way back.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        settle()
    }

    @objc private func settle() {
        runs && window != nil ? mark.run() : mark.hold()
    }

    private func ink() { mark.tint(color.resolvedColor(with: traitCollection).cgColor) }
}
