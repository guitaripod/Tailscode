import TailscodeCore
import UIKit

/// What a stage with nothing on it says and offers: a line or two in the mouth of the opening, and at the
/// foot what can be started from or done about it. All of it is placed by hand, because how big the opening is
/// and what fits into it are decided together.
final class StudioStageColumn: UIView {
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

    private let title = UILabel()
    private let line = UILabel()
    private let starters = StudioStarterGrid()
    private let remedy = UIButton(type: .system)
    private let others = UIStackView()
    private var stand = Stand.mouth
    private var offered: [String] = []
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
        starters.onPick = { [weak self] index in self?.onStarter?(index) }
        remedy.addAction(UIAction { [weak self] _ in self?.onRemedy?(0) }, for: .touchUpInside)
        others.axis = .horizontal
        others.spacing = Theme.Spacing.s
        others.alignment = .center
        [starters, remedy, others].forEach(addSubview)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Takes in what is said and offered now.
    func apply(_ state: StudioStageState) {
        let hasFailed = state.face == .failed
        isHidden = !(state.face == .empty || hasFailed)
        guard !isHidden else { return }
        stand = hasFailed ? (state.picture == nil ? .foot : .over) : (state.isFramed ? .frame : .mouth)
        write(hasFailed ? state.sentence : state.emptyTitle, in: title, as: .cardTitle,
            color: hasFailed ? Theme.Color.danger : Theme.Color.label)
        write(hasFailed ? state.caption : state.emptyBody, in: line, as: .panelFootnote,
            color: stand == .over ? Theme.Color.label : Theme.Color.secondaryLabel)
        line.numberOfLines = hasFailed ? 2 : 0
        line.lineBreakMode = .byTruncatingTail
        hasStarters = !hasFailed && !state.starters.isEmpty
        if hasStarters { starters.show(state.starters) }
        offer(state.remedies)
        setNeedsLayout()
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
        starters.restyle()
    }

    private func offer(_ words: [String]) {
        guard words != offered else { return }
        offered = words
        if let first = words.first {
            var config = Theme.Glass.buttonConfiguration(prominent: true)
            config.cornerStyle = .capsule
            config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 22, bottom: 12, trailing: 22)
            var name = AttributedString(first)
            name.font = Theme.Ramp.font(.control)
            config.attributedTitle = name
            remedy.configuration = config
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
            let button = UIButton(configuration: config)
            button.accessibilityLabel = words
            button.addAction(UIAction { [weak self] _ in self?.onRemedy?(index) }, for: .touchUpInside)
            others.addArrangedSubview(button)
        }
    }

    /// Stands everything in `clear`, and says what is left of it for the opening. `frame` is the rectangle a
    /// framed stage has its words in. What there is no room for goes in the order it can best be spared: the
    /// starters, the explaining line, the lesser things to do. The sentence and the first thing to do never go.
    func place(in clear: CGRect, frame: CGRect) -> CGRect {
        title.isHidden = (title.text ?? "").isEmpty
        line.isHidden = (line.text ?? "").isEmpty
        starters.isHidden = !hasStarters
        remedy.isHidden = offered.isEmpty
        others.isHidden = offered.count < 2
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
            starters.isHidden = true
            room = settleFoot(in: clear)
        }
        let reach = CGFloat(PortalDirector.radius(in: ColosseumRect(room)))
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
        for spared in [starters, line, others] as [UIView] where !spared.isHidden {
            guard textHeight(within: width) + offerHeight(within: width) + Self.gap > clear.height else { break }
            spared.isHidden = true
        }
        let foot = settleFoot(in: clear)
        let height = textHeight(within: width)
        let left = foot.height - height - Self.gap
        guard left >= Self.leastOpening * 0.7 else {
            centreAll(in: clear)
            return clear
        }
        centre(
            in: CGRect(x: foot.minX, y: foot.maxY - height, width: foot.width, height: height), width: width)
        return CGRect(x: clear.minX, y: clear.minY, width: clear.width, height: left)
    }

    private func centreAll(in clear: CGRect) {
        let width = max(0, min(clear.width - 2 * Theme.Spacing.xl, Self.widest))
        for spared in [starters, line, others] as [UIView] where !spared.isHidden {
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
            starters.isHidden ? 0 : starters.height(within: width),
            remedy.isHidden ? 0 : size(of: remedy, within: width).height,
            others.isHidden ? 0 : size(of: others, within: width).height,
        ].filter { $0 > 0 }
        return parts.reduce(0, +) + CGFloat(max(parts.count - 1, 0)) * Theme.Spacing.s
    }

    private func layOffers(in room: CGRect) {
        var top = room.minY
        if !starters.isHidden {
            let height = starters.height(within: room.width)
            starters.frame = CGRect(x: room.minX, y: top, width: room.width, height: height)
            top += height + Theme.Spacing.s
        }
        for view in [remedy, others] where !view.isHidden {
            let size = size(of: view, within: room.width)
            view.frame = CGRect(x: room.midX - size.width / 2, y: top, width: size.width, height: size.height)
            top += size.height + Theme.Spacing.s
        }
    }

    private func size(of view: UIView, within width: CGFloat) -> CGSize {
        let natural = view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return CGSize(width: min(natural.width, width), height: natural.height)
    }

    private func textHeight(within width: CGFloat) -> CGFloat {
        let room = CGSize(width: max(width, 1), height: .greatestFiniteMagnitude)
        let parts = [title, line].filter { !$0.isHidden }.map { ceil($0.sizeThatFits(room).height) }
        return parts.reduce(0, +) + CGFloat(max(parts.count - 1, 0)) * Theme.Spacing.xs
    }

    private func centre(in room: CGRect, width: CGFloat) {
        if stand == .frame, textHeight(within: width) > room.height * Self.framed { line.isHidden = true }
        var top = room.midY - textHeight(within: width) / 2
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

extension ColosseumRect {
    init(_ rect: CGRect) {
        self.init(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height))
    }
}

extension CGRect {
    init(_ rect: ColosseumRect) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}
