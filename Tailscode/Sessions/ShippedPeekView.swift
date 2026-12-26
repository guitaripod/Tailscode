import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// What shipped that says the words in the search field, shown over the list while they are typed:
/// the card opens once the typing pauses, the person's model (or Apple Intelligence on this device)
/// reads the commits once it settles, with sparkles that pulse and a border that breathes while it
/// does, and its pick rises into first place with its sentence. A card of its own above the list,
/// so the list's snapshot never carries a commit and the card comes and goes without moving a row.
@MainActor
final class ShippedPeekView: UIView {
    static let shownRows = 3

    private let card = UIView()
    private let titleLabel = UILabel()
    private let spark = UIImageView(image: UIImage(systemName: "sparkles"))
    private let noteLabel = UILabel()
    private let rows = UIStackView()
    private let ask = ShippedAskView()
    private let more = UIButton(configuration: .plain())
    private var height: NSLayoutConstraint!
    private var drawn: ShippedLive.Face?
    private var drawnRows: [String] = []
    private var shown = false

    var onOpen: ((String, String) -> Void)?
    var onMore: (() -> Void)?
    var onOffer: ((Bool) -> Void)?
    var onInvite: ((Bool) -> Void)?
    var onShownChange: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        alpha = 0
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)

        titleLabel.font = Theme.Ramp.font(.sectionLabel)
        titleLabel.textColor = Theme.Color.secondaryLabel
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        spark.tintColor = Theme.Color.special
        spark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Theme.Ramp.font(.panelFootnote))
        spark.setContentHuggingPriority(.required, for: .horizontal)
        spark.setContentCompressionResistancePriority(.required, for: .horizontal)
        noteLabel.font = Theme.Ramp.font(.panelFootnote)
        noteLabel.textColor = Theme.Color.special
        noteLabel.textAlignment = .right
        noteLabel.lineBreakMode = .byTruncatingHead
        noteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let said = UIStackView(arrangedSubviews: [spark, noteLabel])
        said.axis = .horizontal
        said.spacing = 4
        said.alignment = .center
        let head = UIStackView(arrangedSubviews: [titleLabel, UIView(), said])
        head.axis = .horizontal
        head.spacing = Theme.Spacing.s
        head.alignment = .center

        rows.axis = .vertical
        rows.spacing = 0

        more.configuration?.baseForegroundColor = Theme.Color.secondaryLabel
        more.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 2, trailing: 0)
        more.contentHorizontalAlignment = .leading
        more.addAction(UIAction { [weak self] _ in self?.onMore?() }, for: .primaryActionTriggered)
        ask.isHidden = true

        let column = UIStackView(arrangedSubviews: [head, rows, ask, more])
        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        column.setCustomSpacing(Theme.Spacing.s, after: rows)
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)

        height = heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            height,
            card.leadingAnchor.constraint(equalTo: readableContentGuide.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: readableContentGuide.trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.xs),
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Theme.Spacing.m),
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: Theme.Spacing.s + 2),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Theme.Spacing.xs),
        ])
        isAccessibilityElement = false
        accessibilityLabel = ShippedWords.section
        paint()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: ShippedPeekView, _) in
            view.paint()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The card is measured before its words have wrapped at their final width once; a measure
    /// taken after a layout that disagrees by more than a point is taken as the truth, so a line
    /// that wrapped late never pushes the card's foot out of sight.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard shown, card.bounds.width > 0 else { return }
        let wanted = fittingHeight()
        guard abs(height.constant - wanted) > 1 else { return }
        height.constant = wanted
        DispatchQueue.main.async { [weak self] in self?.superview?.layoutIfNeeded() }
    }

    var isShown: Bool { shown }

    /// What the card says, for a check: the heading, who reads, the rows and the foot.
    var said: [String] {
        guard shown else { return [] }
        var words = [titleLabel.text ?? ""]
        if !noteLabel.isHidden { words.append(noteLabel.text ?? "") }
        for case let row as ShippedPeekRow in rows.arrangedSubviews {
            words.append(row.body.said.title)
            if let why = row.body.said.why { words.append(why) }
        }
        if !ask.isHidden { words.append(contentsOf: ask.said) }
        words.append(more.configuration?.title ?? "")
        return words
    }

    func hide() {
        drawn = nil
        drawnRows = []
        guard shown else { return }
        shown = false
        stopReading()
        settle(to: 0, alpha: 0)
        onShownChange?(false)
    }

    func show(_ face: ShippedLive.Face, namesServer: Bool) {
        guard face.shows, let board = face.board else { return hide() }
        guard face != drawn else { return }
        let before = drawn
        drawn = face
        let shownRows = Array(face.rows.prefix(Self.shownRows))
        titleLabel.text = ShippedWords.header(
            count: shownRows.count, total: shownRows.count, closest: board.closest
        ).uppercased()
        noteLabel.text = face.note
        noteLabel.isHidden = face.note == nil
        spark.isHidden = face.note == nil
        let ids = shownRows.map { $0.id + ($0.why ?? "") }
        if ids != drawnRows {
            let rose = face.isRanked && before?.isRanked != true && before?.query == face.query
            drawRows(shownRows, namesServer: namesServer, rose: rose)
            drawnRows = ids
        }
        drawFoot(face, more: board.total - shownRows.count)
        if face.isReading { startReading() } else { stopReading() }
        let wanted = fittingHeight()
        let opening = !shown
        shown = true
        if opening || abs(height.constant - wanted) > 0.5 { settle(to: wanted, alpha: 1) }
        if opening { onShownChange?(true) }
        if face.isRanked, before?.isRanked != true {
            UIAccessibility.post(notification: .announcement, argument: face.note)
        }
    }

    private func fittingHeight() -> CGFloat {
        let readable = readableContentGuide.layoutFrame.width
        let width = readable > 0 ? readable : (superview?.bounds.width ?? 320) - layoutMargins.left - layoutMargins.right
        let size = card.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return ceil(size.height) + Theme.Spacing.xs + Theme.Spacing.s
    }

    private func drawRows(_ shown: [ShippedSearch.Row], namesServer: Bool, rose: Bool) {
        for view in rows.arrangedSubviews {
            rows.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for (place, result) in shown.enumerated() {
            let row = ShippedPeekRow()
            row.body.configure(result, namesServer: namesServer)
            row.accessibilityLabel = ShippedWords.spoken(result, namesServer: namesServer)
            let profileID = result.profileID
            let sessionID = result.sessionID
            row.addAction(
                UIAction { [weak self] _ in
                    Theme.Haptics.tap()
                    self?.onOpen?(profileID, sessionID)
                }, for: .primaryActionTriggered)
            rows.addArrangedSubview(row)
            if rose { row.arrive(rising: place == 0) }
        }
    }

    private func drawFoot(_ face: ShippedLive.Face, more count: Int) {
        if let candidate = face.offer {
            ask.isHidden = false
            ask.configure(text: ShippedWords.offer(candidate)) { [weak self] yes in self?.onOffer?(yes) }
        } else if face.invites {
            ask.isHidden = false
            ask.configure(
                text: ShippedWords.invite, action: ShippedWords.inviteAction, hint: ShippedWords.inviteHint
            ) { [weak self] yes in self?.onInvite?(yes) }
        } else {
            ask.isHidden = true
        }
        var title = AttributedString(ShippedWords.more(count))
        title.font = Theme.Ramp.font(.panelFootnote)
        more.configuration?.attributedTitle = title
    }

    private func settle(to target: CGFloat, alpha: CGFloat) {
        let change = {
            self.height.constant = target
            self.alpha = alpha
            self.superview?.layoutIfNeeded()
        }
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else {
            change()
            return
        }
        UIView.animate(
            withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0,
            options: [.beginFromCurrentState, .allowUserInteraction], animations: change)
    }

    /// While a model reads: the sparkles pulse, the line beside them shimmers and the card's border
    /// breathes, so the wait reads as work under way rather than a stall.
    private func startReading() {
        spark.addSymbolEffect(.variableColor.iterative, options: .repeating)
        guard !UIAccessibility.isReduceMotionEnabled, card.layer.animation(forKey: "breathe") == nil else { return }
        let ink = Theme.Color.special.resolvedColor(with: traitCollection)
        let breathe = CABasicAnimation(keyPath: "borderColor")
        breathe.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        breathe.fromValue = ink.withAlphaComponent(0.22).cgColor
        breathe.toValue = ink.withAlphaComponent(0.8).cgColor
        breathe.duration = 1.1
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        card.layer.add(breathe, forKey: "breathe")
        let shimmer = CABasicAnimation(keyPath: "opacity")
        shimmer.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        shimmer.fromValue = 0.5
        shimmer.toValue = 1
        shimmer.duration = 1.1
        shimmer.autoreverses = true
        shimmer.repeatCount = .infinity
        noteLabel.layer.add(shimmer, forKey: "shimmer")
    }

    private func stopReading() {
        spark.removeAllSymbolEffects()
        card.layer.removeAnimation(forKey: "breathe")
        noteLabel.layer.removeAnimation(forKey: "shimmer")
    }

    private func paint() {
        let ink = Theme.Color.special.resolvedColor(with: traitCollection)
        card.backgroundColor = ink.withAlphaComponent(0.07).blended(over: Theme.Color.groupedSurface, traits: traitCollection)
        card.layer.borderColor = ink.withAlphaComponent(0.22).cgColor
    }

    /// Presses a row, for a check.
    func press(_ index: Int) {
        guard rows.arrangedSubviews.indices.contains(index) else { return }
        (rows.arrangedSubviews[index] as? ShippedPeekRow)?.sendActions(for: .primaryActionTriggered)
    }
}

/// One commit in the card: the results list's own commit row, highlighted under a finger and
/// opened by a tap.
final class ShippedPeekRow: UIControl {
    let body = ShippedRowView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        body.isUserInteractionEnabled = false
        body.translatesAutoresizingMaskIntoConstraints = false
        addSubview(body)
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            body.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            body.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            body.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        addInteraction(UIPointerInteraction(delegate: nil))
        sendsPrimaryActionOnTap()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.05 : 0.2) {
                self.backgroundColor = self.isHighlighted ? Theme.Color.special.withAlphaComponent(0.12) : .clear
            }
        }
    }

    /// The model's pick rising into first place, and the rows it passed settling below it.
    func arrive(rising: Bool) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        transform = CGAffineTransform(translationX: 0, y: rising ? 22 : -12)
        alpha = rising ? 0 : 0.4
        UIView.animate(
            withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0,
            options: [.allowUserInteraction]
        ) {
            self.transform = .identity
            self.alpha = 1
        }
    }
}
