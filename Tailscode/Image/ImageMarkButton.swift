import TailscodeCore
import UIKit

/// The way into the image studio, wearing how the pictures asked for stand.
///
/// It sits beside the video mark because it is the same machine doing the other thing it can do (one
/// ComfyUI holds both sets of models), and it speaks the same way: light round its own edge
/// (`ForgeRingView`) for what is out, and for how it ended until somebody has looked.
@MainActor
final class ImageMarkButton: UIButton {
    private let ring = ForgeRingView()

    private static let side: CGFloat = 34

    init() {
        super.init(frame: .zero)
        setImage(
            UIImage(
                systemName: ImageGenEntryPoint.symbol,
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .body)), for: .normal)
        accessibilityLabel = ImageGenEntryPoint.spoken(.dark, out: 0)
        isPointerInteractionEnabled = true
        ring.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ring)
        NSLayoutConstraint.activate([
            ring.leadingAnchor.constraint(equalTo: leadingAnchor),
            ring.trailingAnchor.constraint(equalTo: trailingAnchor),
            ring.topAnchor.constraint(equalTo: topAnchor),
            ring.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: Self.side, height: Self.side)
    }

    /// `out` is how many pictures are still owed, for the words beside the light.
    func apply(light: ForgeLight, out: Int, door: ImageGenDoor) {
        ring.show(light)
        accessibilityLabel = ImageGenEntryPoint.spoken(light, out: out)
        accessibilityHint = ImageGenEntryPoint.tooltip(configured: door.isOpen)
        accessibilityValue = door.line
    }
}
