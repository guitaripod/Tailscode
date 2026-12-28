import TailscodeCore
import UIKit

/// What every item of the account reads: the model as it stands, where the cursor and the pointer
/// are, what the person unfolded, and the things an item can ask of the brain. It is one object
/// the account owns and every item holds, so an item draws from it and keeps nothing of its own.
@MainActor
final class BrainAccountEnv {
    var model: NeuralBrainModel
    var interaction: BrainInteraction
    var input: ChatInput = .touch
    var metrics: NeuralStageMetrics
    var cursor: String?
    var hovered: String?
    /// The open step's card unfolds under its row: there is no second column for it.
    var inlineCards = true
    /// The account is a phone's page of its own rather than a panel beside the head: rows a thumb
    /// can hit, air between the items, and presses that open what is under them.
    var isPage = false
    var now = BrainDebug.now
    var lastActivity: Date?
    var justNow: Set<String> = []

    var chooseStep: (String, Bool) -> Void = { _, _ in }
    /// A press on a note or a thought beside the head: the cursor goes to it where it stands.
    var pressStepNote: (String) -> Void = { _ in }
    /// A press on a step's row inside a work line: its card opens under it, or closes.
    var pressStep: (String, Bool) -> Void = { _, _ in }
    var hoverStep: (String?) -> Void = { _ in }
    var copyStep: (String) -> Void = { _ in }
    var replyStep: (String) -> Void = { _ in }
    var copyText: (String) -> Void = { _ in }
    var toggleText: (String) -> Void = { _ in }
    var toggleWork: (String) -> Void = { _ in }
    var moreRows: (String) -> Void = { _ in }
    /// The whole of a step's long output was asked for, or put away.
    var toggleOutput: (String, Bool) -> Void = { _, _ in }
    var openAgent: (String) -> Void = { _ in }
    var menu: (NeuralBrowse.MenuItem, String) -> Void = { _, _ in }
    var relationHover: ([String]?) -> Void = { _ in }
    /// Something an item holds was folded or unfolded: the item is drawn and measured again with
    /// its top held where it is.
    var itemChanged: (String) -> Void = { _ in }
    /// A card changed its own height; its line is measured again and drawn as it stands.
    var cardChanged: (String) -> Void = { _ in }
    var goToAnswer: () -> Void = {}
    var jumpHandler: () -> Void = {}
    var askHandler: () -> Void = {}
    var scrolledHandler: () -> Void = {}
    var outputExpanded = false
    /// Counts the times everything was to be drawn again: a new theme, a new width, a new type size.
    var epoch = 0

    /// Whether a step's card shows the whole of its output: the one the cursor is on follows the
    /// model, and on a page each keeps what was pressed.
    func showsWholeOutput(of step: String) -> Bool {
        isPage ? interaction.wholeOutputs.contains(step) : outputExpanded && step == cursor
    }

    var viewportHeight: CGFloat = 0
    var answerText = ""
    /// What the account's items worked out and keep while they are the same items.
    let memo = BrainAccountMemo()
    /// What each item was made for, by its id: the account's own reading of when one is redrawn.
    var itemKeys: [String: Int] = [:]

    init(model: NeuralBrainModel, interaction: BrainInteraction, metrics: NeuralStageMetrics) {
        self.model = model
        self.interaction = interaction
        self.metrics = metrics
    }

    var list: NeuralStepList { model.stepList }
    var isRunning: Bool { model.turn.outcome == .running }

    /// Whether a work line is open, which only a press on it or a visit to a step in it decides.
    func isOpen(_ id: String) -> Bool { interaction.folds.isOpen(line: id) }

    /// How tall a step's row is in a work line: the list's own height, or a thumb's on a page.
    func rowHeight(_ row: NeuralStepList.Row?) -> CGFloat {
        let height = CGFloat(row?.height(input: input) ?? 28)
        return isPage ? max(TouchSlop.hit, ceil(height * CGFloat(metrics.typeScale) * rowTextScale)) : height
    }

    /// How far a page's step rows grow with the size of text the person reads at. A row beside the
    /// head keeps the list's own cap; a page has the room, up to where a title still fits its row.
    var rowTextScale: CGFloat {
        guard isPage else { return 1 }
        return min(max(UIFontMetrics(forTextStyle: .body).scaledValue(for: 100) / 100, 1), 1.4)
    }
}

/// What an item of the account worked out the last time it was drawn, kept for as long as it is
/// the same item at the same width: its words set in type, where its parts stand and how tall it
/// is. A story is read by scrolling it up and down, and an item that came back on screen used to
/// set its words and measure them again, a millisecond or two of the main thread for each of the
/// three or four items a frame brings in.
@MainActor
final class BrainAccountMemo {
    enum Slot: Hashable {
        case height
        case placement
        case words
        case line
        case fits
    }

    private struct Entry {
        var key: Int
        var values: [Slot: (width: CGFloat, value: Any)] = [:]
    }

    private var entries: [String: Entry] = [:]

    /// What `slot` holds for the item, made now when the item, what it was made for or the width
    /// the slot was worked out at is new. A slot that does not depend on a width is asked at zero.
    func value<T>(_ id: String, key: Int, width: CGFloat, _ slot: Slot, make: () -> T) -> T {
        var entry = entries[id] ?? Entry(key: key)
        if entry.key != key { entry = Entry(key: key) }
        if let kept = entry.values[slot], abs(kept.width - width) < 0.5, let value = kept.value as? T {
            return value
        }
        let made = make()
        entry.values[slot] = (width, made)
        entries[id] = entry
        return made
    }

    /// Lets go of every item that is no longer in the story.
    func keep(only ids: Set<String>) {
        guard entries.count > ids.count else { return }
        entries = entries.filter { ids.contains($0.key) }
    }

    func removeAll() { entries = [:] }

    /// Lets go of what one item worked out, so it is measured again.
    func forget(_ id: String) { entries[id] = nil }
}

extension BrainAccountEnv {
    /// What an item keeps under `slot` while it is the same item at this width.
    func kept<T>(_ id: String, width: CGFloat = 0, _ slot: BrainAccountMemo.Slot, make: () -> T) -> T {
        memo.value(id, key: itemKeys[id] ?? 0, width: width, slot, make: make)
    }
}

/// The measuring every item shares.
@MainActor
enum BrainText {
    static func height(_ text: NSAttributedString?, width: CGFloat, lines: Int = 0) -> CGFloat {
        guard let text, text.length > 0, width > 0 else { return 0 }
        let label = measurer
        label.numberOfLines = lines
        label.attributedText = text
        return ceil(label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }

    static func lineCount(_ text: NSAttributedString, width: CGFloat) -> Int {
        let full = height(text, width: width)
        let one = height(text, width: width, lines: 1)
        return one > 0 ? Int((full / one).rounded()) : 0
    }

    private static let measurer: UILabel = {
        let label = UILabel()
        label.lineBreakMode = .byTruncatingTail
        return label
    }()

    /// A prose paragraph with the words between backticks set as code, in the info colour, and
    /// nothing else rewritten.
    static func prose(
        _ traits: UITraitCollection, _ text: String, role: TypeRole = .answer, color: UIColor = Theme.Color.label
    )
        -> NSAttributedString
    {
        let out = NSMutableAttributedString()
        var code = false
        var run = ""
        func flush() {
            guard !run.isEmpty else { return }
            if code {
                var attributes = BrainType.attributes(traits, .toolDetail, color: Theme.Color.info)
                attributes[.backgroundColor] = Theme.Color.info.wash(0.1)
                out.append(NSAttributedString(string: run, attributes: attributes))
            } else {
                out.append(NSAttributedString(string: run, attributes: BrainType.attributes(traits, role, color: color)))
            }
            run = ""
        }
        for character in text {
            if character == "`" {
                flush()
                code.toggle()
            } else {
                run.append(character)
            }
        }
        flush()
        return out
    }
}

/// One cell of the account's list: it holds the item's own view and asks it how tall it is. It
/// remembers which item it shows and what that item was made for, so a cell handed the item it
/// already shows is left as it is.
@MainActor
final class BrainItemCell: UICollectionViewCell {
    private(set) var content: (UIView & BrainAccountContent)?
    private var shownID: String?
    private var shownKey = 0
    private weak var env: BrainAccountEnv?

    /// Whether the cell already shows this item as it was made for `key`.
    func shows(_ id: String, key: Int) -> Bool {
        content != nil && shownID == id && shownKey == key
    }

    func note(_ id: String, key: Int, env newEnv: BrainAccountEnv) {
        shownID = id
        shownKey = key
        env = newEnv
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func install(_ view: UIView & BrainAccountContent) {
        content?.removeFromSuperview()
        content = view
        contentView.addSubview(view)
        view.frame = contentView.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    /// Uncovers the cell from the height it had to the one it has, so what a press opened appears as
    /// the items under it make way.
    func uncover(from height: CGFloat, motion: BrainAccountMotion) {
        guard height < bounds.height else { return }
        motion.uncover(contentView, from: height)
    }

    /// The height is kept with the item only while the cell shows it as it now is: the list asks a
    /// cell that is about to be drawn again too, and what it was is not how tall it will be.
    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let attributes = layoutAttributes.copy() as! UICollectionViewLayoutAttributes
        let width = attributes.size.width
        attributes.size.height = ScrollCost.time("account.\(reuseIdentifier ?? "-").size") {
            guard let content else { return 44 }
            guard let env, let shownID, env.itemKeys[shownID] == shownKey else {
                return content.height(forWidth: width)
            }
            return env.kept(shownID, width: width, .height) { content.height(forWidth: width) }
        }
        return attributes
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ScrollCost.time("account.\(reuseIdentifier ?? "-").layout") { content?.layoutIfNeeded() }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        content?.prepareForReuse()
    }
}

@MainActor
protocol BrainAccountContent: AnyObject {
    func height(forWidth width: CGFloat) -> CGFloat
    func prepareForReuse()
}

extension BrainAccountContent {
    func prepareForReuse() {}
}

extension BrainAccountEnv {
    struct CardSpec {
        let stepID: String
        let preview: Bool
        let live: Bool
    }

    /// The steps of a work line whose card is open under them: the ones that were pressed and the
    /// one the cursor was brought to. A pointer passing over a row opens nothing.
    func cardSpecs(for work: BrainAccountItem.Work) -> [CardSpec] {
        guard inlineCards else { return [] }
        return interaction.folds.openCards(in: work.stepIDs).map {
            CardSpec(stepID: $0, preview: false, live: isRunningStep($0))
        }
    }

    func isRunningStep(_ id: String) -> Bool {
        guard let step = model.step(id: id) else { return false }
        return isRunning && step.status == .running
    }

    /// The card of a step, made for the width the account has: what the readout used to say about
    /// it, under its row. A step that is running gets the compact one, with the output tail and a
    /// caret, because the note above it already says why.
    func makeCard(for spec: CardSpec) -> BrainStepCard? {
        let lines = metrics.outputLinesShown
        let card = BrainStepCard()
        wire(card, step: spec.stepID)
        if spec.live {
            let value = NeuralReadout.make(
                model: model, subject: .now, now: BrainDebug.now, tz: .current, clock: CACurrentMediaTime(),
                answer: nil, outputLines: lines)
            guard case .now(let now) = value.body, let running = now.step else { return nil }
            card.configure(
                step: running, model: model, style: .init(isPreview: false, isLive: true, bordered: true, isPage: isPage),
                outputExpanded: false, tail: now.tail)
            return card
        }
        let value = NeuralReadout.make(
            model: model, subject: .step(spec.stepID), now: BrainDebug.now, tz: .current,
            clock: CACurrentMediaTime(), answer: nil, outputLines: lines)
        guard case .step(let step) = value.body else { return nil }
        card.configure(
            step: step, model: model, style: .init(isPreview: spec.preview, isLive: false, bordered: true, isPage: isPage),
            outputExpanded: showsWholeOutput(of: spec.stepID))
        return card
    }

    private func wire(_ card: BrainStepCard, step: String) {
        card.onCopy = { [weak self] text in self?.copyText(text) }
        card.onRelation = { [weak self] ids in
            if let first = ids.first { self?.chooseStep(first, false) }
        }
        card.onRelationHover = { [weak self] ids in self?.relationHover(ids) }
        card.onOpenAgent = { [weak self] id in self?.openAgent(id) }
        card.onToggleOutput = { [weak self] expanded in self?.toggleOutput(step, expanded) }
        card.readerViewport = { [weak self] in self?.viewportHeight ?? 0 }
        card.readerOffset = { [weak self] id in self?.interaction.readerOffsets[id] ?? .zero }
        card.onReaderScroll = { [weak self] id, offset in self?.interaction.readerOffsets[id] = offset }
    }
}

extension BrainAccountEnv {
    func jumpToLatest() { jumpHandler() }
    func goToAsk() { askHandler() }
    func scrolledByHand() { scrolledHandler() }
}
