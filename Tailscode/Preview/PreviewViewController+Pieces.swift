import TailscodeCore
import UIKit

final class PreviewClock: TailscodeCore.HostClock, @unchecked Sendable {
    nonisolated(unsafe) weak var owner: PreviewViewController?

    func now() -> TimeInterval { CACurrentMediaTime() }

    func requestDrain() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.owner?.wake() }
        }
    }
}

/// The viewer's one display link, owned here so that the link never holds the viewer: it calls a
/// closure the viewer gave it weakly, and a viewer that has gone leaves a link that stops itself on
/// its first tick. It runs only between `start` and `stop`.
@MainActor
final class PreviewTicker: NSObject {
    var onTick: ((CADisplayLink) -> Void)?
    private var link: CADisplayLink?

    var isRunning: Bool { link != nil }

    func start() {
        guard link == nil else { return }
        let fresh = CADisplayLink(target: self, selector: #selector(fire(_:)))
        fresh.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        fresh.add(to: .main, forMode: .common)
        link = fresh
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func fire(_ link: CADisplayLink) {
        guard let onTick else {
            stop()
            return
        }
        onTick(link)
    }
}

/// A text field in the viewer's own voice: an opaque raised field on the canvas, with the room a
/// finger needs.
@MainActor
final class PreviewField: UITextField {
    override init(frame: CGRect) {
        super.init(frame: frame)
        font = Theme.Ramp.font(.composer)
        textColor = Theme.Color.label
        backgroundColor = Theme.Color.codeBackground
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous
        adjustsFontForContentSizeCategory = true
        heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private let inset = UIEdgeInsets(top: 0, left: Theme.Spacing.m, bottom: 0, right: Theme.Spacing.m)

    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
}

final class PreviewDecodedPicture: @unchecked Sendable {
    let image: CGImage?

    init(_ image: CGImage?) {
        self.image = image
    }
}
