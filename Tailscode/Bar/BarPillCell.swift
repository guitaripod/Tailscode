import TailscodeCore
import UIKit

/// One pill of the bar editor: drawn as it is over the box, a size up for a finger, with what a press on its end
/// does. On the bar that is taking it off, among the ones to choose from it is putting it on.
final class BarPillCell: UICollectionViewCell {
    enum End {
        case takeOff, putOn, write

        var symbol: String {
            switch self {
            case .takeOff: return "xmark"
            case .putOn: return "plus"
            case .write: return "pencil"
            }
        }
    }

    private let capsule = UIView()
    private let icon = UIImageView()
    private let words = UILabel()
    private let end = UIImageView()
    private let row = UIStackView()
    /// Presses the mark at the pill's end, where that is not what the whole pill does.
    private let endButton = UIButton()
    var onEnd: (() -> Void)?
    private static let height: CGFloat = 38
    /// How much of the pill's end is its mark's.
    private static let endReach: CGFloat = 38
    /// The most a pill's words take, which is a line of the narrowest phone with its glyph and its mark.
    private static let widest: CGFloat = 200

    override init(frame: CGRect) {
        super.init(frame: frame)
        capsule.layer.cornerCurve = .continuous
        capsule.layer.cornerRadius = Self.height / 2
        capsule.layer.shadowRadius = 10
        capsule.layer.shadowOffset = CGSize(width: 0, height: 4)
        capsule.translatesAutoresizingMaskIntoConstraints = false
        words.font = Theme.Ramp.font(ChatChrome.factRole(on: .touch))
        words.adjustsFontForContentSizeCategory = true
        words.textColor = Theme.Color.label
        words.lineBreakMode = .byTruncatingTail
        icon.tintColor = Theme.Color.secondaryLabel
        icon.contentMode = .center
        end.tintColor = Theme.Color.secondaryLabel
        end.contentMode = .center
        for view in [icon, end] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        [icon, words, end].forEach(row.addArrangedSubview)
        row.setCustomSpacing(Theme.Spacing.s, after: words)
        contentView.addSubview(capsule)
        capsule.addSubview(row)
        let bottom = capsule.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        bottom.priority = .defaultHigh
        let trailing = capsule.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        trailing.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            capsule.topAnchor.constraint(equalTo: contentView.topAnchor),
            capsule.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            bottom, trailing,
            capsule.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.height),
            row.leadingAnchor.constraint(equalTo: capsule.leadingAnchor, constant: Theme.Spacing.m),
            row.trailingAnchor.constraint(equalTo: capsule.trailingAnchor, constant: -Theme.Spacing.m),
            row.topAnchor.constraint(greaterThanOrEqualTo: capsule.topAnchor, constant: Theme.Spacing.xs),
            row.centerYAnchor.constraint(equalTo: capsule.centerYAnchor),
            words.widthAnchor.constraint(lessThanOrEqualToConstant: Self.widest),
        ])
        endButton.translatesAutoresizingMaskIntoConstraints = false
        endButton.addAction(UIAction { [weak self] _ in self?.onEnd?() }, for: .touchUpInside)
        contentView.addSubview(endButton)
        NSLayoutConstraint.activate([
            endButton.topAnchor.constraint(equalTo: capsule.topAnchor),
            endButton.bottomAnchor.constraint(equalTo: capsule.bottomAnchor),
            endButton.trailingAnchor.constraint(equalTo: capsule.trailingAnchor),
            endButton.widthAnchor.constraint(equalToConstant: Self.endReach),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// - Parameter isIcon: the pill is its glyph alone on the bar, which the editor shows by letting its name fade
    ///   and never by dropping it, or nobody could tell which one it is.
    func show(symbol: String, title: String, end mark: End, isIcon: Bool = false, isOut: Bool = false) {
        icon.image = Self.glyph(symbol, size: 13, weight: .semibold)
        icon.tintColor = isIcon ? Theme.Color.label : Theme.Color.secondaryLabel
        words.text = title
        words.textColor = isIcon ? Theme.Color.tertiaryLabel : Theme.Color.label
        end.image = Self.glyph(mark.symbol, size: 11, weight: .bold)
        endButton.isHidden = mark != .takeOff
        end.tintColor = mark == .putOn ? Theme.Color.accent : Theme.Color.secondaryLabel
        capsule.backgroundColor = ChatChip.fillColor(ChatChrome.boxFill)
        contentView.alpha = isOut ? 0.4 : 1
        accessibilityLabel = title
        accessibilityValue = isIcon ? Localized.text("Icon only") : nil
        accessibilityTraits = isOut ? [.button, .notEnabled] : .button
    }

    /// Never wider than a line, which the layout ends the app over: the words are cut short instead.
    override func preferredLayoutAttributesFitting(
        _ attributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let fitted = super.preferredLayoutAttributesFitting(attributes)
        if let line = superview?.bounds.width { fitted.size.width = min(fitted.size.width, line - BarEditorViewController.sides) }
        return fitted
    }

    /// Whether a finger holds the pill off the bar.
    var isLifted = false {
        didSet {
            guard isLifted != oldValue else { return }
            let animator = UIViewPropertyAnimator(duration: 0.25, dampingRatio: 0.7) { [self] in
                capsule.transform = isLifted ? CGAffineTransform(scaleX: 1.08, y: 1.08) : .identity
                capsule.backgroundColor = isLifted ? Theme.Color.accent : ChatChip.fillColor(ChatChrome.boxFill)
                capsule.layer.shadowOpacity = isLifted ? 0.25 : 0
            }
            animator.startAnimation()
            [icon, end].forEach { $0.tintColor = isLifted ? Theme.Color.onAccent : Theme.Color.secondaryLabel }
            words.textColor = isLifted ? Theme.Color.onAccent : Theme.Color.label
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        isLifted = false
    }

    override var isHighlighted: Bool {
        didSet { capsule.alpha = isHighlighted ? 0.6 : 1 }
    }

    private static func glyph(_ name: String, size: CGFloat, weight: UIImage.SymbolWeight) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: weight))
    }
}

/// The name of a group of pills, and over the first of them the line that explains the bar above.
final class BarEditorCaption: UICollectionReusableView {
    private let note = UILabel()
    private let title = UILabel()
    private let stack = UIStackView()
    private lazy var top = stack.topAnchor.constraint(equalTo: topAnchor)

    override init(frame: CGRect) {
        super.init(frame: frame)
        [note, title].forEach(stack.addArrangedSubview)
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xl
        stack.translatesAutoresizingMaskIntoConstraints = false
        note.font = .preferredFont(forTextStyle: .footnote)
        title.font = .preferredFont(forTextStyle: .subheadline)
        title.accessibilityTraits = .header
        for label in [note, title] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
            label.textColor = Theme.Color.secondaryLabel
        }
        addSubview(stack)
        NSLayoutConstraint.activate([
            top,
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func say(_ words: String, after line: String? = nil) {
        title.text = words
        note.text = line
        note.isHidden = line == nil
        top.constant = line == nil ? 0 : Theme.Spacing.s
    }
}

/// The card the bar stands on in its editor.
final class BarEditorCard: UICollectionReusableView {
    static let kind = "bar.card"

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.groupedSurface
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
