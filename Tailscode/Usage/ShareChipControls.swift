import TailscodeCore
import UIKit

/// One module's switch, as a capsule that holds the whole thought: the module's own symbol, its
/// name, and — where Core has one for this account — the value that module would put in the
/// picture, set after the name in tabular digits so the chip is one object and the number never
/// floats loose beside it.
///
/// The three states are told by more than colour: a module in the picture wears the accent's wash
/// with the accent on its symbol, one that is off is a soft fill with the dim ink, and one the
/// account cannot fill is a bare outline that refuses the press and keeps its reason for a screen
/// reader (and for the line under the row, which is where the reason is written for a reader's
/// eyes: a sentence inside a capsule is what wraps the capsule into the next row).
final class ShareModuleChip: UIControl {
    static let minimumHeight: CGFloat = 44

    let module: ShareModule
    private(set) var isOn = false
    private(set) var factText: String?

    private let glyph = UIImageView()
    private let name = UILabel()
    private let fact = UILabel()

    init(module: ShareModule) {
        self.module = module
        super.init(frame: .zero)
        glyph.image = UIImage(systemName: module.symbolName)
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline)
        glyph.adjustsImageSizeForAccessibilityContentSizeCategory = true
        glyph.contentMode = .scaleAspectFit
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        glyph.setContentCompressionResistancePriority(.required, for: .horizontal)
        name.text = module.title
        name.font = Theme.Ramp.font(.control)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 1
        fact.font = Theme.Ramp.font(.panelFootnote).monospacedDigits()
        fact.adjustsFontForContentSizeCategory = true
        fact.numberOfLines = 1
        fact.isHidden = true
        let row = UIStackView(arrangedSubviews: [glyph, name, fact])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.isUserInteractionEnabled = false
        addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.m),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
            heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumHeight),
        ])
        isAccessibilityElement = true
        accessibilityLabel = module.title
        dress()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        layer.cornerCurve = .continuous
    }

    override var isHighlighted: Bool {
        didSet {
            guard isEnabled else { return }
            alpha = isHighlighted ? 0.72 : 1
        }
    }

    override var isEnabled: Bool {
        didSet { dress() }
    }

    func apply(_ state: ShareFit.ChipState, unavailable: Bool, fact text: String?) {
        isOn = state == .on
        let reason: String?
        if case .blocked(let why) = state { reason = why } else { reason = nil }
        factText = (text?.isEmpty ?? true) ? nil : text
        fact.text = factText
        fact.isHidden = factText == nil
        isEnabled = !unavailable
        accessibilityValue = factText
        accessibilityHint = reason
        var traits: UIAccessibilityTraits = [.button]
        if isOn { traits.insert(.selected) }
        if unavailable { traits.insert(.notEnabled) }
        accessibilityTraits = traits
        dress()
        setNeedsLayout()
    }

    private func dress() {
        let ground: UIColor
        let ink: UIColor
        if !isEnabled {
            ground = .clear
            ink = Theme.Color.secondaryLabel
            layer.borderWidth = 1
            layer.borderColor = Theme.Color.separator.resolvedColor(with: traitCollection).cgColor
        } else if isOn {
            ground = Theme.Color.accent.withAlphaComponent(0.24)
            ink = Theme.Color.label
            layer.borderWidth = 0
        } else {
            ground = Theme.Color.reasoningBackground
            ink = Theme.Color.secondaryLabel
            layer.borderWidth = 0
        }
        backgroundColor = ground
        name.textColor = ink
        glyph.tintColor = isEnabled ? (isOn ? Theme.Color.accent : Theme.Color.secondaryLabel)
            : Theme.Color.tertiaryLabel
        fact.textColor = isOn ? Theme.Color.label.withAlphaComponent(0.68) : Theme.Color.tertiaryLabel
    }
}

/// A preset or the dice, drawn as a tile rather than a pill: the symbol and the name on the first
/// line and what it puts on the picture under them, at a width the grid decides so every tile in
/// a row is the same size and the tagline wraps inside it instead of dragging the shape wider.
final class ShareTile: UIControl {
    enum Kind {
        case preset(SharePreset)
        case surprise
    }

    let kind: Kind
    private(set) var isCurrent = false

    private let glyph = UIImageView()
    private let title = UILabel()
    private let tagline = UILabel()
    private let ground = UIView()

    var preset: SharePreset? {
        if case .preset(let preset) = kind { return preset }
        return nil
    }

    var titleText: String {
        switch kind {
        case .preset(let preset): return preset.title
        case .surprise: return ShareSurprise.title
        }
    }

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        glyph.image = UIImage(systemName: symbolName)
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline)
        glyph.adjustsImageSizeForAccessibilityContentSizeCategory = true
        glyph.contentMode = .scaleAspectFit
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        glyph.setContentCompressionResistancePriority(.required, for: .horizontal)
        title.text = titleText
        title.font = Theme.Ramp.font(.control)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        tagline.font = Theme.Ramp.font(.panelFootnote)
        tagline.adjustsFontForContentSizeCategory = true
        tagline.numberOfLines = 0
        let head = UIStackView(arrangedSubviews: [glyph, title])
        head.axis = .horizontal
        head.alignment = .firstBaseline
        head.spacing = Theme.Spacing.s
        let column = UIStackView(arrangedSubviews: [head, tagline])
        column.axis = .vertical
        column.alignment = .fill
        column.spacing = Theme.Spacing.xs
        column.isUserInteractionEnabled = false
        addSubview(column)
        column.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.m),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 72),
        ])
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        accessibilityLabel = titleText
        accessibilityTraits = .button
        tagline.text = taglineText
        dress()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            guard isEnabled else { return }
            alpha = isHighlighted ? 0.72 : 1
        }
    }

    override var isEnabled: Bool {
        didSet { dress() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.borderColor = borderColor
    }

    /// The tile's line under its name: Core's tagline, or — where the preset cannot be on offer —
    /// the reason in Core's own words, which is worth more than the tagline it replaces.
    func apply(tagline text: String, reason why: String?, current: Bool) {
        isCurrent = current
        isEnabled = why == nil
        tagline.text = why ?? text
        accessibilityValue = why ?? text
        accessibilityHint = why
        if why != nil { accessibilityTraits = [.button, .notEnabled] } else { accessibilityTraits = .button }
        dress()
    }

    private var symbolName: String {
        switch kind {
        case .preset(let preset): return preset.symbolName
        case .surprise: return "die.face.5"
        }
    }

    private var taglineText: String {
        switch kind {
        case .preset(let preset): return preset.tagline
        case .surprise: return ShareSurprise.hint
        }
    }

    private var isSurprise: Bool {
        if case .surprise = kind { return true }
        return false
    }

    /// Turns the dice on the spot when the roll is asked for. The glyph turns, never the tile:
    /// the grid gives a tile a frame, and a frame set under a transform bakes the turn into the
    /// bounds of a view that is only ever supposed to be a rectangle.
    func turn() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(
            withDuration: 0.16, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            self.glyph.transform = CGAffineTransform(rotationAngle: .pi / 9)
        } completion: { _ in
            UIView.animate(
                withDuration: 0.22, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]
            ) {
                self.glyph.transform = .identity
            }
        }
    }

    /// The dice are an action among presets and wear the accent's wash so they read as the one
    /// tile that is not a picture already made. A preset the picture already is wears the accent
    /// ring, so the tiles say which one the modules in the flow below came from.
    private func dress() {
        let ink: UIColor
        if !isEnabled {
            ground.backgroundColor = .clear
            ink = Theme.Color.tertiaryLabel
        } else if isSurprise {
            ground.backgroundColor = Theme.Color.accent.withAlphaComponent(0.16)
            ink = Theme.Color.label
        } else if isCurrent {
            ground.backgroundColor = Theme.Color.accent.withAlphaComponent(0.16)
            ink = Theme.Color.label
        } else {
            ground.backgroundColor = Theme.Color.reasoningBackground
            ink = Theme.Color.label
        }
        layer.borderWidth = isEnabled && (isSurprise || isCurrent) ? 1 : 0.5
        layer.borderColor = borderColor
        title.textColor = ink
        glyph.tintColor = isEnabled && (isSurprise || isCurrent) ? Theme.Color.accent : ink
        tagline.textColor = isEnabled ? Theme.Color.secondaryLabel : Theme.Color.tertiaryLabel
        setNeedsLayout()
    }

    private var borderColor: CGColor {
        let color: UIColor =
            isEnabled && (isSurprise || isCurrent) ? Theme.Color.accent : Theme.Color.separator
        return color.resolvedColor(with: traitCollection).cgColor
    }
}

/// Presets laid out in a fixed number of columns and rows of equal tiles: the shape decides the
/// width, so a long tagline wraps in place and two rows of presets never come out ragged. A wide
/// sheet fits three, a phone two.
final class ShareTileGrid: UIView {
    private static let gap = Theme.Spacing.s

    private var tiles: [UIView] = []
    private var measuredWidth: CGFloat = 0
    private var measuredColumns = 0

    func set(_ views: [UIView]) {
        tiles.forEach { $0.removeFromSuperview() }
        tiles = views
        tiles.forEach(addSubview)
        measuredWidth = 0
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override var intrinsicContentSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width
        return CGSize(width: UIView.noIntrinsicMetric, height: place(width: width, apply: false))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: place(width: size.width, apply: false))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        _ = place(width: bounds.width, apply: true)
        if abs(measuredWidth - bounds.width) > 0.5 {
            measuredWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }

    private func columns(for width: CGFloat) -> Int {
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory { return 1 }
        return width >= 520 ? 3 : 2
    }

    @discardableResult
    private func place(width: CGFloat, apply: Bool) -> CGFloat {
        guard width > 0, !tiles.isEmpty else { return 0 }
        let columns = columns(for: width)
        let gap = Self.gap
        let column = floor((width - CGFloat(columns - 1) * gap) / CGFloat(columns))
        let tallest = tiles.map { tile in
            tile.systemLayoutSizeFitting(
                CGSize(width: column, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            ).height
        }.max() ?? 0
        let height = ceil(tallest)
        for (index, tile) in tiles.enumerated() {
            let row = index / columns
            let place = index % columns
            if apply {
                tile.frame = CGRect(
                    x: CGFloat(place) * (column + gap), y: CGFloat(row) * (height + gap),
                    width: column, height: height)
            }
        }
        if measuredColumns != columns {
            measuredColumns = columns
            invalidateIntrinsicContentSize()
        }
        let rows = (tiles.count + columns - 1) / columns
        return CGFloat(rows) * height + CGFloat(rows - 1) * gap
    }
}
