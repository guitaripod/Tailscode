import TailscodeCore
import UIKit

/// The chat's living face as a control: a finger down on it pours out everything the chat can do
/// (`FacePanelView`), and one that stays down slides on to what it wants and lets go there. The face may
/// stand taller than the bar it is in, so the control takes the place it is given and the face is centred
/// over it, its flames free to pass its edges.
@MainActor
final class HeaderFaceButton: UIControl {
    /// A finger landed, or a screen reader or a pad pressed.
    var onOpen: (() -> Void)?
    /// Where the finger that opened the panel is now, once it has left the face.
    var onSlide: ((UITouch) -> Void)?
    /// That finger lifted, after it had left the face.
    var onLift: (() -> Void)?
    /// The system took that finger for something else.
    var onLose: (() -> Void)?

    /// What hangs from the face while it is open.
    weak var panel: FacePanelView?

    /// Whether the panel is about to be made ready, and the kind of turn it was last ready for.
    var isReadying = false
    var readiedWhileBusy: Bool?

    private var hasSlid = false
    private let face: AgentFaceView
    /// What a bar is asked for, whatever the face's own size, so no bar grows to hold it.
    private static let height: CGFloat = 44

    init(face: AgentFaceView) {
        self.face = face
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(face)
        NSLayoutConstraint.activate([
            face.centerXAnchor.constraint(equalTo: centerXAnchor),
            face.centerYAnchor.constraint(equalTo: centerYAnchor),
            widthAnchor.constraint(equalTo: face.widthAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
        addAction(UIAction { [weak self] _ in self?.onOpen?() }, for: .touchDown)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = String(localized: "Conversation actions")
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .circle)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }

    /// The face's square in `view`, without the air its aura burns in, and as large as it is when no finger is on it:
    /// what hangs from it is laid out before the press that shrinks it.
    func faceFrame(in view: UIView) -> CGRect {
        guard let superview else { return convert(face.frame, to: view) }
        let middle = superview.convert(center, to: view)
        return face.frame.offsetBy(dx: middle.x - bounds.midX, dy: middle.y - bounds.midY)
    }

    override func accessibilityActivate() -> Bool {
        onOpen?()
        return true
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        hasSlid = false
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        hasSlid = hasSlid || !face.frame.insetBy(dx: -6, dy: -6).contains(touch.location(in: self))
        if hasSlid { onSlide?(touch) }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if hasSlid { onLift?() }
        hasSlid = false
    }

    override func cancelTracking(with event: UIEvent?) {
        if hasSlid { onLose?() }
        hasSlid = false
    }
}
