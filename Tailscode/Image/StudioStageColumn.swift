import MidgarMedia
import MidgarMediaUI
import TailscodeCore
import UIKit

/// What a stage with nothing on it says and offers: a line or two in the mouth of the opening, and at the
/// foot what can be started from or done about it. All of it is placed by hand, because how big the opening is
/// and what fits into it are decided together.
final class StudioStageColumn: UIView, MediaStageFurniture {
    /// What an empty stage can be started from. Told before the stage is told that it is empty.
    var starters: [StudioStarter] = []
    /// What went wrong, where there is more to say of it than one line. Told before the stage is told that it failed.
    var trouble: StudioTrouble?
    var onStarter: ((Int) -> Void)?
    var onRemedy: ((Int) -> Void)?

    private enum Stand {
        /// In the middle of a round opening.
        case mouth
        /// In the middle of the frame a render will fill.
        case frame
        /// Under the opening.
        case foot
        /// Over a picture that is let go of.
        case over
    }

    private let mark = UIImageView()
    private let title = UILabel()
    private let line = UILabel()
    private let grid = StudioStarterGrid()
    private let remedy = UIButton(type: .system)
    private let others = UIStackView()
    private var stand = Stand.mouth
    private var offered: [String] = []
    private var offeredDetails: [String?] = []
    private var hasStarters = false

    private static let gap = Theme.Spacing.m
    private static let widest: CGFloat = 440
    /// How much of a circle's width and height words may take and still have it closed round them.
    private static let mouth = CGSize(width: 1.46, height: 1.24)
    /// How much of a frame's height they may.
    private static let framed: CGFloat = 0.66
    /// The least height worth opening a circle in.
    private static let leastOpening: CGFloat = 170

    override init(frame: CGRect) {
        super.init(frame: frame)
        for label in [title, line] {
            label.numberOfLines = 0
            label.textAlignment = .center
            addSubview(label)
        }
        title.accessibilityTraits = .header
        mark.contentMode = .center
        mark.isAccessibilityElement = false
        mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 30, weight: .regular)
        addSubview(mark)
        grid.onPick = { [weak self] index in self?.onStarter?(index) }
        remedy.addAction(UIAction { [weak self] _ in self?.onRemedy?(0) }, for: .touchUpInside)
        others.axis = .horizontal
        others.spacing = Theme.Spacing.s
        others.alignment = .center
        [grid, remedy, others].forEach(addSubview)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Takes in what is said and offered now. A stage that stopped with a picture on it says so under the picture.
    func apply(_ state: MediaStageState, look: MediaStageLook) {
        let isEmpty = state.face == .empty, hasFailed = state.face == .failed || trouble != nil
        isHidden = !(isEmpty || hasFailed || state.face == .stopped && state.picture == nil)
        guard !isHidden else { return }
        stand = hasFailed ? state.picture == nil ? .foot : .over : isEmpty && state.isFramed ? .frame : .mouth
        let told = hasFailed ? trouble : nil
        wear(told)
        let isLoud = hasFailed && told?.tone != .notice && told?.symbol == nil
        write(isEmpty ? state.emptyTitle : state.sentence, in: title, as: .cardTitle,
            color: isEmpty || stand == .over || told?.symbol != nil ? look.label : isLoud ? look.danger : look.warning)
        write(isEmpty ? state.emptyBody : state.caption, in: line, as: .panelFootnote,
            color: stand == .over ? look.label : look.quiet)
        line.numberOfLines = isEmpty || told?.symbol != nil ? 0 : 2
        line.lineBreakMode = .byTruncatingTail
        hasStarters = isEmpty && !starters.isEmpty
        if hasStarters { grid.show(starters) }
        offer(state.remedies, details: told?.remedies.map(\.detail) ?? [])
        setNeedsLayout()
    }

    /// The mark over the words, for what has one: a hand for a rule, a clock for a wait.
    private func wear(_ told: StudioTrouble?) {
        mark.image = told?.symbol.flatMap { UIImage(systemName: $0) }
        mark.tintColor = told?.tone == .notice ? Theme.Color.accent : Theme.Color.warning
        mark.isHidden = mark.image == nil
    }

    /// Writes a line so that its last word never stands alone under the others.
    private func write(_ words: String?, in label: UILabel, as rank: TypeRole, color: UIColor) {
        var face = Theme.Ramp.attributes(rank, color: color, alignment: .center)
        if let paragraph = (face[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle {
            paragraph.lineBreakStrategy = .pushOut
            face[.paragraphStyle] = paragraph
        }
        label.attributedText = NSAttributedString(string: words ?? "", attributes: face)
    }

    /// Takes in the size somebody reads at.
    func restyle() {
        offered = []
        grid.restyle()
    }

    private func offer(_ words: [String], details: [String?]) {
        guard words != offered || details != offeredDetails else { return }
        offered = words
        offeredDetails = details
        if let first = words.first {
            var config = Theme.Glass.buttonConfiguration(prominent: true)
            config.cornerStyle = .capsule
            config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 22, bottom: 12, trailing: 22)
            var name = AttributedString(first)
            name.font = Theme.Ramp.font(.control)
            config.attributedTitle = name
            remedy.configuration = config
            remedy.titleLabel?.textAlignment = .center
            remedy.accessibilityLabel = first
        }
        others.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, words) in words.enumerated().dropFirst() {
            var config = Theme.Glass.buttonConfiguration()
            config.cornerStyle = .capsule
            config.baseForegroundColor = Theme.Color.label
            config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
            var name = AttributedString(words)
            name.font = Theme.Ramp.font(.sectionLabel)
            config.attributedTitle = name
            let detail = details.indices.contains(index) ? details[index] : nil
            if let detail {
                var line = AttributedString(detail)
                line.font = Theme.Ramp.font(.panelFootnote)
                line.foregroundColor = Theme.Color.secondaryLabel
                config.attributedSubtitle = line
                config.titleAlignment = .center
                config.titlePadding = 2
            }
            let button = UIButton(configuration: config)
            button.accessibilityLabel = words
            button.accessibilityValue = detail
            button.addAction(UIAction { [weak self] _ in self?.onRemedy?(index) }, for: .touchUpInside)
            others.addArrangedSubview(button)
        }
    }

    /// Stands everything in `clear`, and says what is left of it for the opening: nothing where the words need all of it,
    /// and the opening steps back behind them. `frame` is the rectangle a framed stage has its words in. What there is no
    /// room for goes in the order it can best be spared: the starters, the explaining line, the lesser things to do. The
    /// sentence and the first thing to do never go.
    func place(in clear: CGRect, frame: CGRect) -> CGRect {
        title.isHidden = (title.text ?? "").isEmpty
        line.isHidden = (line.text ?? "").isEmpty
        grid.isHidden = !hasStarters
        remedy.isHidden = offered.isEmpty
        others.isHidden = offered.count < 2
        turnOthers(within: min(clear.width - 2 * Theme.Spacing.xl, Self.widest))
        switch stand {
        case .mouth: return speakFromInside(clear)
        case .frame:
            let foot = settleFoot(in: clear)
            centre(in: frame.intersection(foot), width: max(0, frame.width - 2 * Theme.Spacing.s))
            return foot
        case .foot: return standUnder(clear)
        case .over:
            centreAll(in: clear)
            return clear
        }
    }

    private func speakFromInside(_ clear: CGRect) -> CGRect {
        var room = settleFoot(in: clear)
        if room.height < Self.leastOpening, hasStarters {
            grid.isHidden = true
            room = settleFoot(in: clear)
        }
        let reach = CGFloat(MediaPortalDirector.radius(in: MediaRect(room)))
        let width = reach * Self.mouth.width
        if textHeight(within: width) > reach * Self.mouth.height { line.isHidden = true }
        guard textHeight(within: width) > reach * 1.7 else {
            centre(in: room, width: width)
            return room
        }
        return standUnder(clear)
    }

    /// Words, then what can be done, at the foot, and the opening over them where it still has a size.
    private func standUnder(_ clear: CGRect) -> CGRect {
        let width = min(clear.width - 2 * Theme.Spacing.xl, Self.widest)
        for spared in [grid, line, others] as [UIView] where !spared.isHidden {
            guard textHeight(within: width) + offerHeight(within: width) + Self.gap > clear.height else { break }
            spared.isHidden = true
        }
        let foot = settleFoot(in: clear)
        let height = textHeight(within: width)
        let left = foot.height - height - Self.gap
        guard left >= Self.leastOpening * 0.7 else {
            centreAll(in: clear)
            return .zero
        }
        centre(
            in: CGRect(x: foot.minX, y: foot.maxY - height, width: foot.width, height: height), width: width)
        return CGRect(x: clear.minX, y: clear.minY, width: clear.width, height: left)
    }

    private func centreAll(in clear: CGRect) {
        let width = max(0, min(clear.width - 2 * Theme.Spacing.xl, Self.widest))
        for spared in [grid, line, others] as [UIView] where !spared.isHidden {
            guard textHeight(within: width) + offerHeight(within: width) + Self.gap > clear.height else { break }
            spared.isHidden = true
        }
        let offers = offerHeight(within: width)
        let words = textHeight(within: width)
        let whole = words + (offers > 0 ? offers + Self.gap : 0)
        let top = clear.midY - whole / 2
        centre(in: CGRect(x: clear.minX, y: top, width: clear.width, height: words), width: width)
        layOffers(
            in: CGRect(x: clear.midX - width / 2, y: top + words + Self.gap, width: width, height: offers))
    }

    /// Stands what is offered at the foot and says what is left over it.
    private func settleFoot(in clear: CGRect) -> CGRect {
        let width = max(0, min(clear.width - 2 * Theme.Spacing.m, StudioStarterGrid.maximumWidth))
        let height = offerHeight(within: width)
        guard height > 0 else { return clear }
        layOffers(
            in: CGRect(
                x: clear.midX - width / 2, y: clear.maxY - height - Theme.Spacing.s, width: width, height: height))
        return CGRect(
            x: clear.minX, y: clear.minY, width: clear.width,
            height: max(0, clear.height - height - Theme.Spacing.s - Self.gap))
    }

    private func offerHeight(within width: CGFloat) -> CGFloat {
        let parts = [
            grid.isHidden ? 0 : grid.height(within: width),
            remedy.isHidden ? 0 : size(of: remedy, within: width).height,
            others.isHidden ? 0 : size(of: others, within: width).height,
        ].filter { $0 > 0 }
        return parts.reduce(0, +) + CGFloat(max(parts.count - 1, 0)) * Theme.Spacing.s
    }

    private func layOffers(in room: CGRect) {
        var top = room.minY
        if !grid.isHidden {
            let height = grid.height(within: room.width)
            grid.frame = CGRect(x: room.minX, y: top, width: room.width, height: height)
            top += height + Theme.Spacing.s
        }
        for view in [remedy, others] where !view.isHidden {
            let size = size(of: view, within: room.width)
            view.frame = CGRect(x: room.midX - size.width / 2, y: top, width: size.width, height: size.height)
            top += size.height + Theme.Spacing.s
        }
    }

    /// What `view` takes in `width`: a button whose words are wider than that wraps them, and its height is theirs.
    private func size(of view: UIView, within width: CGFloat) -> CGSize {
        let natural = view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        guard natural.width > width else { return natural }
        if let button = view as? UIButton { return CGSize(width: width, height: Self.height(of: button, within: width)) }
        let fitted = view.systemLayoutSizeFitting(
            CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: fitted.height)
    }

    /// How tall a button is whose words wrap in `width`, in the letters the button draws them with.
    private static func height(of button: UIButton, within width: CGFloat) -> CGFloat {
        guard let configuration = button.configuration, var title = configuration.attributedTitle else {
            return button.intrinsicContentSize.height
        }
        if let dressed = configuration.titleTextAttributesTransformer, let worn = title.runs.first?.attributes {
            title.setAttributes(dressed(worn))
        }
        let insets = configuration.contentInsets
        let words = NSAttributedString(title).boundingRect(
            with: CGSize(width: max(width - insets.leading - insets.trailing, 1), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return ceil(words.height) + insets.top + insets.bottom
    }

    /// The lesser things to do stand beside each other while they fit, and under each other once their words do not.
    private func turnOthers(within width: CGFloat) {
        guard !others.isHidden else { return }
        let abreast = others.arrangedSubviews.reduce(others.spacing * CGFloat(max(others.arrangedSubviews.count - 1, 0))) {
            $0 + $1.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        }
        let isStacked = offeredDetails.contains { $0 != nil } || abreast > width
        let axis: NSLayoutConstraint.Axis = isStacked ? .vertical : .horizontal
        if others.axis != axis { others.axis = axis }
    }

    private func textHeight(within width: CGFloat) -> CGFloat {
        let room = CGSize(width: max(width, 1), height: .greatestFiniteMagnitude)
        let parts = [title, line].filter { !$0.isHidden }.map { ceil($0.sizeThatFits(room).height) }
        return parts.reduce(0, +) + CGFloat(max(parts.count - 1, 0)) * Theme.Spacing.xs + markHeight
    }

    private var markHeight: CGFloat { mark.isHidden ? 0 : Self.markSide + Self.gap }

    private static let markSide: CGFloat = 36

    private func centre(in room: CGRect, width: CGFloat) {
        if stand == .frame, textHeight(within: width) > room.height * Self.framed { line.isHidden = true }
        var top = room.midY - textHeight(within: width) / 2
        if !mark.isHidden {
            mark.frame = CGRect(x: room.midX - Self.markSide / 2, y: top, width: Self.markSide, height: Self.markSide)
            top += markHeight
        }
        for label in [title, line] where !label.isHidden {
            let height = ceil(
                label.sizeThatFits(CGSize(width: max(width, 1), height: .greatestFiniteMagnitude)).height)
            label.stand(in: CGRect(x: room.midX - width / 2, y: top, width: width, height: height))
            top += height + Theme.Spacing.xs
        }
    }
}

extension UIView {
    /// Goes to a rectangle at its full size from the start, so words on the way there are never seen cut.
    func stand(in rect: CGRect) {
        UIView.performWithoutAnimation { bounds.size = rect.size }
        center = CGPoint(x: rect.midX, y: rect.midY)
    }
}
