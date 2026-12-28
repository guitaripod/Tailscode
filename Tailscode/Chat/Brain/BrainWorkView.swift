import TailscodeCore
import UIKit

@MainActor
final class BrainWorkView: UIView, BrainAccountContent {
    private let line = UIControl()
    private let chevron = UIImageView()
    private var markViews: [UIView] = []
    private let words = UILabel()
    /// How many steps the line holds: a page's line is one target, so it says a number and links nowhere.
    private let count = UILabel()
    private let chip = BrainTextButton(title: " ", bordered: false) {}
    private let frameView = UIView()
    private var rowViews: [BrainStepRowView] = []
    private var cards: [(stepID: String, card: BrainStepCard, key: Int)] = []
    private let moreButton = BrainTextButton(title: " ", bordered: false) {}
    private let moreNote = UILabel()
    private var item: BrainAccountItem?
    private var work: BrainAccountItem.Work?
    private var env: BrainAccountEnv?
    private var open = false
    private var shown: [String] = []
    private var cardAfter: [String: BrainAccountEnv.CardSpec] = [:]
    private var capped = 0
    /// How far down its own steps the line is held, so it stays at the top of the page.
    private var pinned: CGFloat = 0
    /// Where the rows stood before the work was last drawn again, for the slide to where they are.
    private var rowsBefore: [String: CGFloat] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        line.layer.cornerRadius = 8
        line.layer.cornerCurve = .continuous
        line.layer.borderWidth = 1
        line.addTarget(self, action: #selector(lineTapped), for: .touchUpInside)
        chevron.contentMode = .center
        line.addSubview(chevron)
        words.lineBreakMode = .byTruncatingTail
        words.numberOfLines = 1
        line.addSubview(words)
        line.addSubview(chip)
        line.addSubview(count)
        addSubview(line)
        frameView.layer.borderWidth = 1
        frameView.layer.cornerRadius = 8
        frameView.layer.cornerCurve = .continuous
        frameView.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        addSubview(frameView)
        frameView.addSubview(moreButton)
        moreNote.numberOfLines = 0
        frameView.addSubview(moreNote)
        bringSubviewToFront(line)
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func lineTapped() {
        guard let item, let env else { return }
        Theme.Haptics.selection()
        env.toggleWork(item.id)
    }

    func configure(item newItem: BrainAccountItem, work newWork: BrainAccountItem.Work, env newEnv: BrainAccountEnv) {
        rowsBefore = item?.id == newItem.id && open ? currentRows() : [:]
        item = newItem
        work = newWork
        env = newEnv
        open = newEnv.isOpen(newItem.id)
        chevron.image = BrainCanvas.image(open ? "chevron.down" : "chevron.right", size: 9, weight: .bold)?
            .withTintColor(Theme.Color.secondaryLabel.resolvedColor(with: traitCollection), renderingMode: .alwaysOriginal)
        line.backgroundColor = BrainCanvas.raised
        line.layer.borderColor = (open ? BrainCanvas.rule : Theme.Color.separator).resolvedColor(with: traitCollection).cgColor
        line.layer.maskedCorners =
            open ? [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        frameView.backgroundColor = BrainCanvas.raised.wash(0.6)
        frameView.layer.borderColor = BrainCanvas.rule.resolvedColor(with: traitCollection).cgColor
        buildLine(newWork)
        buildRows(newWork)
        accessibilityElements = readingOrder()
        line.isAccessibilityElement = true
        line.accessibilityLabel = words.attributedText?.string
        line.accessibilityTraits = .button
        line.accessibilityValue = open ? Localized.text("Expanded") : Localized.text("Collapsed")
        setNeedsLayout()
    }

    /// The zones' marks at the head of the line, in the views the line already has.
    private func buildMarks(_ work: BrainAccountItem.Work) {
        let clusters = work.clusters.prefix(4)
        while markViews.count > clusters.count { markViews.removeLast().removeFromSuperview() }
        while markViews.count < clusters.count {
            let icon = BrainShapeIcon()
            line.addSubview(icon)
            markViews.append(icon)
        }
        for (icon, cluster) in zip(markViews, clusters) {
            (icon as? BrainShapeIcon)?.set(shape: cluster.zone.shape, color: BrainCanvas.zone(cluster.zone))
        }
    }

    private func buildLine(_ work: BrainAccountItem.Work) {
        buildMarks(work)
        let made = { [self] in lineWords(work) }
        words.attributedText = (item.flatMap { item in env?.kept(item.id, .line, make: made) }) ?? made()
        let range = work.numbers.first.map { first -> String in
            let last = work.numbers.last ?? first
            return first == last ? "#\(first)" : "#\(first)\u{2013}\(last)"
        } ?? ""
        count.isHidden = env?.isPage != true
        chip.isHidden = !count.isHidden
        count.attributedText = NSAttributedString(
            string: "\(work.stepIDs.count)",
            attributes: BrainType.attributes(traitCollection, .rowStamp, color: Theme.Color.secondaryLabel, alignment: .right))
        words.numberOfLines = env?.isPage == true ? 2 : 1
        let target = work.firstFailedStepID ?? work.stepIDs.first
        chip.configure(title: range, bordered: false) { [weak self] in
            guard let target else { return }
            self?.env?.chooseStep(target, false)
        }
        chip.accessibilityLabel = Localized.text("Steps %@", range)
    }

    /// What the line says: its clauses with their marks, the word for what was fixed, and how
    /// many more there are.
    private func lineWords(_ work: BrainAccountItem.Work) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let (shown, more) = clauses(work)
        for (index, clause) in shown.enumerated() {
            if index > 0 {
                out.append(
                    NSAttributedString(
                        string: "  \u{00B7}  ",
                        attributes: BrainType.attributes(traitCollection, .control, color: Theme.Color.secondaryLabel)))
            }
            let ink: UIColor
            var symbol: String?
            switch clause.verdict {
            case .failed: (ink, symbol) = (Theme.Color.danger, "xmark")
            case .tryingAgain: (ink, symbol) = (Theme.Color.warning, "exclamationmark.triangle")
            default: (ink, symbol) = (Theme.Color.label, nil)
            }
            if let symbol, let image = BrainCanvas.image(symbol, size: 10) {
                let attachment = NSTextAttachment()
                attachment.image = image.withTintColor(ink.resolvedColor(with: traitCollection), renderingMode: .alwaysOriginal)
                attachment.bounds = CGRect(x: 0, y: -1, width: image.size.width, height: image.size.height)
                out.append(NSAttributedString(attachment: attachment))
                out.append(NSAttributedString(string: " "))
            }
            out.append(
                NSAttributedString(string: clause.text, attributes: BrainType.attributes(traitCollection, .control, color: ink)))
            if clause.verdict == .done, isCheck(clause), let image = BrainCanvas.image("checkmark", size: 10, weight: .bold) {
                let attachment = NSTextAttachment()
                attachment.image = image.withTintColor(Theme.Color.accent.resolvedColor(with: traitCollection), renderingMode: .alwaysOriginal)
                attachment.bounds = CGRect(x: 0, y: -1, width: image.size.width, height: image.size.height)
                out.append(NSAttributedString(string: " "))
                out.append(NSAttributedString(attachment: attachment))
            }
        }
        if let detours = work.detourWords {
            let quiet = Theme.Color.secondaryLabel
            out.append(NSAttributedString(string: "   ", attributes: BrainType.attributes(traitCollection, .control, color: quiet)))
            let symbol = BrainCanvas.symbol(for: work.detoursAllFixed ? .fixed : .movedOn)
            if let symbol, let image = BrainCanvas.image(symbol, size: 10) {
                let attachment = NSTextAttachment()
                attachment.image = image.withTintColor(quiet.resolvedColor(with: traitCollection), renderingMode: .alwaysOriginal)
                attachment.bounds = CGRect(x: 0, y: -1, width: image.size.width, height: image.size.height)
                out.append(NSAttributedString(attachment: attachment))
                out.append(NSAttributedString(string: " "))
            }
            out.append(NSAttributedString(string: detours, attributes: BrainType.attributes(traitCollection, .control, color: quiet)))
        }
        if more > 0 {
            out.append(
                NSAttributedString(
                    string: "  " + Localized.text("+%lld more", more),
                    attributes: BrainType.attributes(traitCollection, .control, color: Theme.Color.secondaryLabel)))
        }
        return out
    }

    /// At most four clauses and how many more there are.
    private func clauses(_ work: BrainAccountItem.Work) -> ([BrainAccountItem.Clause], Int) {
        let limit = 4
        guard work.clauses.count > limit else { return (work.clauses, 0) }
        return (Array(work.clauses.prefix(limit)), work.clauses.count - limit)
    }

    private func isCheck(_ clause: BrainAccountItem.Clause) -> Bool {
        guard let env, let id = clause.stepIDs.first, let step = env.model.step(id: id),
            let command = step.call?.call.input?["command"]?.stringValue
        else { return false }
        return NeuralHuman.classify(command).checkKind != nil
    }

    private static let initialRows = 40
    private static let rowStride = 40
    private static let rowMax = 400

    /// The row views a line of `count` steps draws in: the ones it has, more made and the rest let
    /// go. A line a running turn is writing into is drawn again for every step that arrives, and
    /// made forty rows for it each time.
    private func fitRows(_ count: Int) {
        while rowViews.count > count { rowViews.removeLast().removeFromSuperview() }
        while rowViews.count < count {
            let view = BrainStepRowView()
            view.onClick = { [weak self] id, double in self?.env?.pressStep(id, double) }
            view.onHover = { [weak self] id in self?.env?.hoverStep(id) }
            view.onMenu = { [weak self] item, id in self?.env?.menu(item, id) }
            view.menuSections = { [weak self] row in
                self?.env.map { NeuralBrowse.menuSections(for: row, in: $0.list) } ?? []
            }
            view.onCopy = { [weak self] id in self?.env?.copyStep(id) }
            frameView.addSubview(view)
            rowViews.append(view)
        }
    }

    private func buildRows(_ work: BrainAccountItem.Work) {
        var held = cards
        cards = []
        defer { for entry in held { entry.card.removeFromSuperview() } }
        cardAfter = [:]
        shown = []
        guard open, let env, let itemID = item?.id else {
            fitRows(0)
            frameView.isHidden = true
            return
        }
        frameView.isHidden = false
        let specs = env.cardSpecs(for: work)
        var cap = min(work.stepIDs.count, env.interaction.rowCaps[itemID] ?? Self.initialRows)
        for spec in specs {
            if let at = work.stepIDs.firstIndex(of: spec.stepID) { cap = max(cap, min(work.stepIDs.count, at + 1)) }
        }
        capped = cap
        shown = Array(work.stepIDs.prefix(cap))
        let list = env.list
        shown = shown.filter { list.row(id: $0) != nil }
        fitRows(shown.count)
        for (index, id) in shown.enumerated() {
            guard let row = list.row(id: id) else { continue }
            var context = BrainStepRowView.Context()
            context.previous = index > 0 ? list.row(id: shown[index - 1]) : nil
            context.next = index + 1 < shown.count ? list.row(id: shown[index + 1]) : nil
            context.isCursor = env.isPage ? env.interaction.folds.showsCard(of: id) : env.cursor == id
            context.isPage = env.isPage
            context.scale = env.rowTextScale
            context.isHovered = env.hovered == id && env.cursor != id
            context.query = list.filter.query
            context.input = env.input
            context.total = list.total
            rowViews[index].configure(row: row, context: context)
        }
        for spec in specs where shown.contains(spec.stepID) {
            let key = cardKey(spec, env: env)
            if let at = held.firstIndex(where: { $0.stepID == spec.stepID && $0.key == key }) {
                cards.append(held.remove(at: at))
                cardAfter[spec.stepID] = spec
                continue
            }
            guard let card = env.makeCard(for: spec) else { continue }
            card.onLayoutChange = { [weak env] in env?.cardChanged(itemID) }
            frameView.addSubview(card)
            cards.append((spec.stepID, card, key))
            cardAfter[spec.stepID] = spec
        }
        let remaining = work.stepIDs.count - cap
        if remaining > 0 {
            moreButton.isHidden = cap >= Self.rowMax
            moreNote.isHidden = cap < Self.rowMax
            if cap >= Self.rowMax {
                moreNote.attributedText = NSAttributedString(
                    string: Localized.text("%lld more steps are in the list", remaining),
                    attributes: BrainType.attributes(traitCollection, .rowStamp, color: Theme.Color.secondaryLabel))
            } else {
                let step = min(remaining, Self.rowStride)
                moreButton.configure(
                    title: step == 1 ? Localized.text("Show 1 more step") : Localized.text("Show %lld more steps", step),
                    bordered: false
                ) { [weak env] in
                    env?.moreRows(itemID)
                }
            }
        } else {
            moreButton.isHidden = true
            moreNote.isHidden = true
        }
    }

    /// What a card was made for: a card that would say the same is kept as it is, with whatever was
    /// unfolded in it.
    private func cardKey(_ spec: BrainAccountEnv.CardSpec, env: BrainAccountEnv) -> Int {
        var hasher = Hasher()
        hasher.combine(spec.live)
        hasher.combine(env.showsWholeOutput(of: spec.stepID))
        hasher.combine(env.model.turn.outcome)
        hasher.combine(traitCollection.userInterfaceStyle)
        hasher.combine(env.epoch)
        if let step = env.model.step(id: spec.stepID) {
            hasher.combine(step.status)
            hasher.combine(step.recovered)
            hasher.combine(step.outputLines.count)
            hasher.combine(step.call?.call.output?.utf8.count ?? 0)
        }
        return hasher.finalize()
    }

    /// The line, then each step with its card after it.
    private func readingOrder() -> [Any] {
        var order: [Any] = [line]
        for (id, view) in zip(shown, rowViews) {
            order.append(view)
            if let card = cards.first(where: { $0.stepID == id })?.card { order.append(card) }
        }
        if !moreButton.isHidden, open { order.append(moreButton) }
        return order
    }

    /// Holds the line `depth` points down the steps it is the head of, never past the last of them.
    func pin(at depth: CGFloat) {
        let lowest = max(0, bounds.height - line.bounds.height - 8)
        let next = open && env?.isPage == true ? min(max(depth, 0), lowest) : 0
        guard next != pinned else { return }
        pinned = next
        line.frame.origin.y = next
    }

    /// Where a step's row stands in the view, nil where it is not among the rows made.
    func rowFrame(of step: String) -> CGRect? {
        guard open, let at = shown.firstIndex(of: step), rowViews.indices.contains(at) else { return nil }
        layoutIfNeeded()
        return rowViews[at].frame.offsetBy(dx: 0, dy: frameView.frame.minY)
    }

    private func currentRows() -> [String: CGFloat] {
        Dictionary(zip(shown, rowViews.map(\.frame.minY)), uniquingKeysWith: { first, _ in first })
    }

    /// Slides the rows under a card that opened or closed to where they now stand, and uncovers the
    /// card as they go.
    func settle(_ motion: BrainAccountMotion) {
        layoutIfNeeded()
        let before = rowsBefore
        rowsBefore = [:]
        guard open, !before.isEmpty else { return }
        for (id, view) in zip(shown, rowViews) {
            if let was = before[id] { motion.slide(view, from: was - view.frame.minY) }
        }
        guard let moved = zip(shown, rowViews).first(where: { id, view in
            before[id].map { abs($0 - view.frame.minY) > 0.5 } ?? false
        }), let at = shown.firstIndex(of: moved.0), at > 0 else { return }
        for (index, entry) in cards.enumerated() {
            guard let row = shown.firstIndex(of: entry.stepID) else { continue }
            if row == at - 1 {
                motion.uncover(entry.card, from: 0)
            } else if row >= at, cards.indices.contains(index), let was = before[entry.stepID] {
                motion.slide(entry.card, from: was - rowViews[row].frame.minY)
            }
        }
    }

    private struct Placement {
        var line: CGFloat
        var rows: [CGRect]
        var cards: [CGRect]
        var more: CGFloat
        var frame: CGFloat
        var total: CGFloat
    }

    private func placement(width: CGFloat) -> Placement {
        let line = lineHeight(width: width)
        guard open, let env else {
            return Placement(line: line, rows: [], cards: [], more: 0, frame: 0, total: line)
        }
        let inner = width - 2
        let lead: CGFloat = env.isPage ? 10 : 36
        let tail: CGFloat = env.isPage ? 10 : 12
        var y: CGFloat = 4
        var rowFrames: [CGRect] = []
        var cardFrames: [CGRect] = []
        let list = env.list
        var cardIndex = 0
        for id in shown {
            let height = env.rowHeight(list.row(id: id))
            rowFrames.append(CGRect(x: 0, y: y, width: inner, height: height))
            y += height
            if cardIndex < cards.count, cards[cardIndex].stepID == id {
                let card = cards[cardIndex].card
                let cardWidth = inner - lead - tail
                let fit = card.fittedHeight(width: cardWidth)
                cardFrames.append(CGRect(x: lead, y: y + 4, width: cardWidth, height: fit))
                y += fit + 12
                cardIndex += 1
            }
        }
        var more: CGFloat = 0
        if !moreButton.isHidden || !moreNote.isHidden {
            more = env.isPage ? 44 : 30
            y += more
        }
        y += 4
        return Placement(line: line, rows: rowFrames, cards: cardFrames, more: more, frame: y, total: line + y)
    }

    /// How tall the line is: one row beside the head, and on a page as many as its words take, two
    /// at the most, with a thumb's room around them.
    private func lineHeight(width: CGFloat) -> CGFloat {
        guard env?.isPage == true else { return 36 }
        let room = max(60, width - wordsLeading - 14 - countWidth - 10)
        return max(TouchSlop.hit, BrainText.height(words.attributedText, width: room, lines: 2) + 22)
    }

    private var wordsLeading: CGFloat { 24 + CGFloat(markViews.count) * 20 + 6 }
    private var countWidth: CGFloat { ceil(count.attributedText?.size().width ?? 0) + 1 }

    static func fit(_ view: UIView, width: CGFloat) -> CGFloat {
        view.frame = CGRect(x: 0, y: 0, width: width, height: 10)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        return ceil(
            view.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height)
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        guard work != nil else { return 36 }
        return placement(width: width).total
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let place = placement(width: bounds.width)
        if !open { pinned = 0 }
        pinned = min(pinned, max(0, bounds.height - place.line - 8))
        line.frame = CGRect(x: 0, y: pinned, width: bounds.width, height: place.line)
        chevron.frame = CGRect(x: 6, y: 0, width: 14, height: place.line)
        var x: CGFloat = 24
        for view in markViews {
            view.frame = CGRect(x: x, y: (place.line - 18) / 2, width: 18, height: 18)
            x += 20
        }
        let chipSize = chip.intrinsicContentSize
        chip.frame = CGRect(x: bounds.width - 10 - chipSize.width, y: (place.line - chipSize.height) / 2, width: chipSize.width, height: chipSize.height)
        let textSize = words.attributedText?.size() ?? .zero
        if env?.isPage == true {
            let width = countWidth
            count.frame = CGRect(x: bounds.width - 14 - width, y: 0, width: width, height: place.line)
            words.frame = CGRect(
                x: x + 6, y: 0, width: max(60, count.frame.minX - 10 - x - 6), height: place.line)
        } else {
            words.frame = CGRect(x: x + 6, y: (place.line - ceil(textSize.height)) / 2, width: max(0, chip.frame.minX - x - 14), height: ceil(textSize.height))
        }
        guard open else { return }
        frameView.frame = CGRect(x: 0, y: place.line, width: bounds.width, height: place.frame)
        for (view, frame) in zip(rowViews, place.rows) { view.frame = frame }
        for (entry, frame) in zip(cards, place.cards) { entry.card.frame = frame }
        if place.more > 0 {
            let y = (place.rows.last?.maxY ?? 4) + (place.cards.last.map { $0.maxY + 8 - (place.rows.last?.maxY ?? 0) } ?? 0)
            let base = max(y, (place.cards.last?.maxY ?? 0) + 8)
            let size = moreButton.intrinsicContentSize
            moreButton.frame = CGRect(x: 14, y: base + 4, width: size.width, height: place.more - 8)
            moreNote.frame = CGRect(x: 14, y: base + 4, width: bounds.width - 28, height: 22)
        }
    }
}
