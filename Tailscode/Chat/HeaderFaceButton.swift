import TailscodeCore
import UIKit

/// The chat's living face as a control: a tap or a hold opens everything the chat can do, built
/// afresh each time. The face may stand taller than the bar it is in, so the control takes the
/// place it is given and the face is centred over it, its flames free to pass its edges.
@MainActor
final class HeaderFaceButton: UIControl {
    /// What the menu holds, asked for as it opens.
    var menu: (() -> UIMenu?)?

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
        isContextMenuInteractionEnabled = true
        showsMenuAsPrimaryAction = true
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

    override func menuAttachmentPoint(for configuration: UIContextMenuConfiguration) -> CGPoint {
        CGPoint(x: bounds.midX, y: max(bounds.maxY, face.frame.maxY))
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let menu = menu?() else { return nil }
        return UIContextMenuConfiguration.offering(actionProvider: { _ in menu })
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? { bareFace }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? { bareFace }

    /// The face with its aura and nothing behind it, so the menu never lifts a square plate out of
    /// the bar.
    private var bareFace: UITargetedPreview? {
        guard face.window != nil else { return nil }
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.shadowPath = UIBezierPath()
        parameters.visiblePath = UIBezierPath(rect: face.bounds.insetBy(dx: -face.bleed, dy: -face.bleed))
        return UITargetedPreview(view: face, parameters: parameters)
    }
}
