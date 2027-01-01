import TailscodeCore
import UIKit

/// The avatar a peer's chat wears everywhere else, or the avatars a foot stands for, one over the
/// next, painted once for what is shown and never while it moves. One on its own has a dot
/// in its lower corner while it waits, works or failed, and only the dot moves, by the render server
/// (`setActivityMotion`), and holds still under Reduce Motion.
@MainActor
final class PeerFacesView: UIView {
    private struct Shown: Equatable {
        let faces: [PeerFace]
        let side: CGFloat
    }

    private let picture = UIImageView()
    private let dot = UIView()
    private var shown = Shown(faces: [], side: 0)

    /// How much of an avatar the next one leaves in sight.
    private static let step: CGFloat = 0.72
    private static let most = 7
    private static let dotShare: CGFloat = 0.34
    /// What an avatar keeps of its colours once its peer is over.
    private static let receded: CGFloat = 0.55

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        picture.contentMode = .center
        [picture, dot].forEach(addSubview)
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self, UITraitDisplayScale.self,
            ThemeIdentityTrait.self,
        ]) { (view: PeerFacesView, _) in view.paint() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(moveDot), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// How wide `count` avatars of `side` stand.
    static func width(of count: Int, side: CGFloat) -> CGFloat {
        count == 0 ? 0 : side + CGFloat(min(count, most) - 1) * (side * step).rounded()
    }

    func show(_ faces: [PeerFace], side: CGFloat) {
        let next = Shown(faces: Array(faces.prefix(Self.most)), side: side)
        guard next != shown else { return }
        shown = next
        paint()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = bounds
        let side = (shown.side * Self.dotShare).rounded()
        dot.bounds.size = CGSize(width: side, height: side)
        dot.center = CGPoint(x: bounds.maxX - side / 2 + 1, y: bounds.midY + shown.side / 2 - side / 2 + 1)
        dot.layer.cornerRadius = side / 2
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { moveDot() }
    }

    private func paint() {
        picture.image = shown.faces.isEmpty ? nil : row()
        let tone = shown.faces.count == 1 ? shown.faces[0].standing.tone : .quiet
        dot.isHidden = tone == .quiet
        dot.backgroundColor = tone.color
        setNeedsLayout()
        moveDot()
    }

    @objc private func moveDot() {
        let motion = dot.isHidden ? .still : shown.faces.first?.standing.motion ?? .still
        dot.layer.setActivityMotion(motion.honoring(reduceMotion: UIAccessibility.isReduceMotionEnabled))
    }

    /// The avatars side by side, each cut out of the one before it so two of a kind stay two.
    private func row() -> UIImage {
        let side = shown.side
        let advance = (side * Self.step).rounded()
        let size = CGSize(width: Self.width(of: shown.faces.count, side: side), height: side)
        let format = UIGraphicsImageRendererFormat(for: traitCollection)
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            for (index, face) in shown.faces.enumerated() {
                let box = CGRect(x: CGFloat(index) * advance, y: 0, width: side, height: side)
                if index > 0 {
                    context.cgContext.setBlendMode(.clear)
                    context.cgContext.fillEllipse(in: box.insetBy(dx: -1, dy: -1))
                    context.cgContext.setBlendMode(.normal)
                }
                let isOver = face.standing == .done || face.standing == .offline
                avatar(face.crest, side: side).draw(in: box, blendMode: .normal, alpha: isOver ? Self.receded : 1)
            }
        }
    }

    private func avatar(_ crest: AgentCrest, side: CGFloat) -> UIImage {
        if let hero = crest.hero { return BrandMarkImage.drawn(MarkLook(hero), side: side, in: traitCollection) }
        let words = NSAttributedString(
            string: crest.initial,
            attributes: [
                .font: UIFont.systemFont(ofSize: side * 0.7, weight: .bold),
                .foregroundColor: Theme.Color.crest(crest).resolvedColor(with: traitCollection),
            ])
        let size = words.size()
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            words.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2))
        }
    }
}
