import TailscodeCore
import UIKit

/// The way into the Studio, wearing where its work is.
///
/// A clip is minutes of another machine's card and the phone is expected to be put away while it is made,
/// so the one place the app is always looking at, Home's own chrome, says what is being made elsewhere as
/// light round its own edge (`ForgeRingView`): working, waiting, landed or broken, and nothing at all once
/// the person has looked at how it ended. One light speaks for both lanes (``StudioDoorLight``), and a press
/// opens the lane it speaks for.
@MainActor
final class StudioMarkButton: UIButton {
    private let ring = ForgeRingView()

    private static let side: CGFloat = 34

    init() {
        super.init(frame: .zero)
        setImage(
            UIImage(
                systemName: StudioEntryPoint.symbol,
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .body)), for: .normal)
        accessibilityLabel = StudioEntryPoint.title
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

    func apply(_ reading: StudioDoorLight) {
        ring.show(reading.light)
        accessibilityLabel = reading.label()
        accessibilityHint = StudioEntryPoint.tooltip(configured: StudioDoorLight.isConfigured)
    }
}

extension StudioDoorLight {
    /// How both lanes stand on this device now.
    @MainActor
    static var now: StudioDoorLight {
        let pictures = StudioNotices.shared
        return read(
            image: pictures.light, out: pictures.out, video: ForgeRunner.shared.light, last: StudioLaneMemory.lane())
    }

    /// Whether a machine that makes pictures or clips is known.
    @MainActor
    static var isConfigured: Bool { ImageGenDoor.current().isOpen || ForgeRunner.shared.endpoint != nil }
}
