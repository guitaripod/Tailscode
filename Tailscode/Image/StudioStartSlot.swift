import TailscodeCore
import UIKit

/// The slot beside the words for what the next render starts from, the same on both screens: dashed
/// and named while it is empty, and wearing the last picture handed in once it is not, with how many
/// there are when that is more than one.
final class StudioStartSlot: UIButton {
    private let ring = CAShapeLayer()
    private let tally = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        showsMenuAsPrimaryAction = true
        clipsToBounds = false
        ring.fillColor = nil
        ring.lineWidth = 1.5
        ring.lineDashPattern = [4, 3]
        layer.addSublayer(ring)
        tally.textAlignment = .center
        tally.layer.cornerRadius = 9
        tally.layer.masksToBounds = true
        tally.isUserInteractionEnabled = false
        tally.isAccessibilityElement = false
        addSubview(tally)
        wear(nil, symbol: Self.empty, holding: 0)
        repaintsLayers()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static let empty = "photo.badge.plus"

    override func layoutSubviews() {
        super.layoutSubviews()
        ring.frame = bounds
        let radius = min(StudioDock.innerRadius - 1, max(0, min(bounds.width, bounds.height) / 2 - 1))
        ring.path = CGPath(
            roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerWidth: radius, cornerHeight: radius, transform: nil)
        ring.strokeColor = Theme.Color.tertiaryLabel.cgColor
        tally.frame = CGRect(x: bounds.maxX - 13, y: -5, width: 18, height: 18)
        bringSubviewToFront(tally)
    }

    /// `picture` is what is held as the slot can show it, or nil while it is read, when `symbol` stands
    /// for it.
    func wear(_ picture: UIImage?, symbol: String, holding: Int) {
        var config = UIButton.Configuration.plain()
        config.cornerStyle = .fixed
        config.background.cornerRadius = StudioDock.innerRadius
        config.background.backgroundColor = Theme.Color.label.withAlphaComponent(0.06)
        config.imagePlacement = .top
        config.imagePadding = 3
        config.titleLineBreakMode = .byTruncatingTail
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 3, bottom: 4, trailing: 3)
        if let picture {
            config.background.image = picture
            config.background.imageContentMode = .scaleAspectFill
        } else {
            config.image = UIImage(
                systemName: symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular))
            var caption = AttributedString(ForgeField.frame.label)
            caption.font = Theme.Font.capped(.caption2, maximum: 11)
            config.attributedTitle = caption
            config.baseForegroundColor = holding == 0 ? Theme.Color.secondaryLabel : Theme.Color.accent
        }
        configuration = config
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.6
        ring.isHidden = holding > 0
        tally.isHidden = holding < 2
        tally.backgroundColor = Theme.Color.accent
        tally.attributedText = NSAttributedString(
            string: "\(holding)",
            attributes: [
                .font: Theme.Font.capped(.caption2, maximum: 12), .foregroundColor: Theme.Color.onAccent,
            ])
        setNeedsLayout()
    }
}
