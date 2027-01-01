import TailscodeCore
import UIKit

/// A turn as its page opens: what it is for, what is happening or what it came to, the figures
/// worth a look, the story by stages that open where they stand, and then what went wrong, what
/// changed and what was checked. Every row is a way into the turn step by step, which the page
/// holds beside it.
///
/// It is told what to show and keeps only what a person opened here, so a turn that moves redraws
/// the rows whose words moved and nothing under the finger.
@MainActor
final class BriefView: UIView, UICollectionViewDelegate {
    /// What the page needs of the turn, read once for each time it moves.
    struct Content {
        var account: NeuralAccount
        var vitals: NeuralAccount.Vitals
        var pane: NeuralGistPane?
        var brief: NeuralBrief
        var ask: NeuralStep?
    }

    /// Goes to a step in the turn step by step.
    var onStep: ((String) -> Void)?
    /// Goes to the approval or the question in the chat.
    var onAsk: (() -> Void)?
    var onAnswer: (() -> Void)?
    var onCopy: ((String) -> Void)?
    /// Quotes words into the message box.
    var onReply: ((String) -> Void)?

    private(set) var list: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var items: [String: BriefItem] = [:]
    private var content: Content?
    private var openStages = Set<String>()
    private var closedNow = false
    private var showsAll = Set<BriefSection>()
    private var showsPlan = false

    /// Goes up with every change of theme, brightness or text size, after which no row is as drawn.
    private var look = 0
    nonisolated static let fewest = 5

    override init(frame: CGRect) {
        super.init(frame: frame)
        var config = UICollectionLayoutListConfiguration(appearance: .plain)
        config.showsSeparators = false
        config.backgroundColor = .clear
        list = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        list.backgroundColor = .clear
        list.alwaysBounceVertical = true
        list.contentInsetAdjustmentBehavior = .never
        list.delegate = self
        list.accessibilityLabel = NeuralGistWords.title
        for kind in BriefItem.Kind.allCases {
            list.register(kind.cell, forCellWithReuseIdentifier: kind.rawValue)
        }
        source = UICollectionViewDiffableDataSource<Int, String>(collectionView: list) {
            [weak self] list, path, id in
            guard let self, let item = self.items[id] else { return nil }
            let cell = list.dequeueReusableCell(withReuseIdentifier: item.kind.rawValue, for: path) as! BriefCell
            self.fill(cell, with: item)
            return cell
        }
        addSubview(list)
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self,
        ]) { (view: BriefView, _) in
            view.look += 1
            var snapshot = view.source.snapshot()
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
            view.source.apply(snapshot, animatingDifferences: false)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        list.frame = bounds
    }

    var bottomInset: CGFloat {
        get { list.contentInset.bottom }
        set {
            list.contentInset.bottom = newValue
            list.verticalScrollIndicatorInsets.bottom = newValue
        }
    }

    /// Draws an item in a row that does not show it already: one that scrolled away and back is
    /// worn by the same item, and a figure tile or an answer set in markdown costs a frame to make.
    private func fill(_ cell: BriefCell, with item: BriefItem) {
        let standing = BriefCell.Shown(item: item, look: look)
        if cell.shown != standing {
            ScrollCost.time("brief.\(item.kind.rawValue).show") { cell.show(item) }
            cell.shown = standing
        }
        if let facts = cell as? BriefFactsCell {
            facts.onFact = { [weak self] kind in self?.reveal(kind) }
        }
        if let ask = cell as? BriefAskCell {
            ask.onGo = { [weak self] in self?.onAsk?() }
            ask.onStep = { [weak self] id in self?.onStep?(id) }
        }
    }

    /// Takes the turn as it stands.
    func show(_ next: Content, animated: Bool = false) {
        content = next
        rebuild(animated: animated)
    }

    /// Opens a stage and brings it to the top, for a page asked for at one.
    func open(stage index: Int) {
        guard let stages = content?.brief.stages, stages.indices.contains(index) else { return }
        openStages.insert(stages[index].id)
        if stages[index].row.mark == .now { closedNow = false }
        rebuild(animated: false)
        scroll(to: stages[index].id, animated: false)
    }

    /// The stage a running turn is in is open until a person closes it; any other is shut until
    /// one opens it.
    private func isOpen(_ stage: NeuralBrief.Stage) -> Bool {
        stage.row.mark == .now ? !closedNow : openStages.contains(stage.id)
    }

    private func rebuild(animated: Bool) {
        guard let content else { return }
        let made = BriefItem.make(
            content: content, isOpen: isOpen, showsAll: showsAll, showsPlan: showsPlan)
        let before = items
        items = Dictionary(made.map { ($0.id, $0.item) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        let ids = made.map(\.id).filter { seen.insert($0).inserted }
        let standing = Set(source.snapshot().itemIdentifiers)
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(ids, toSection: 0)
        let changed = ids.filter { standing.contains($0) && before[$0] != items[$0] }
        guard !changed.isEmpty || ids != source.snapshot().itemIdentifiers else { return }
        snapshot.reconfigureItems(changed)
        source.apply(snapshot, animatingDifferences: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    private func reveal(_ kind: NeuralBrief.Fact.Kind) {
        Theme.Haptics.selection()
        let section: BriefSection
        switch kind {
        case .changed: section = .changed
        case .checks: section = .checks
        case .errors: section = .errors
        }
        scroll(to: section.headingID, animated: true)
    }

    private func scroll(to id: String, animated: Bool) {
        guard let path = source.indexPath(for: id) else { return }
        list.layoutIfNeeded()
        list.scrollToItem(at: path, at: .top, animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        source.itemIdentifier(for: indexPath).flatMap { items[$0] }?.isPressable ?? false
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        source.itemIdentifier(for: indexPath).flatMap { items[$0] }?.isPressable ?? false
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let id = source.itemIdentifier(for: indexPath), let item = items[id] else { return }
        press(item)
    }

    private func press(_ item: BriefItem) {
        switch item {
        case .stage(let stage, _, _, _):
            Theme.Haptics.selection()
            if stage.row.mark == .now {
                closedNow.toggle()
            } else if openStages.remove(stage.id) == nil {
                openStages.insert(stage.id)
            }
            rebuild(animated: true)
        case .plan:
            Theme.Haptics.selection()
            showsPlan.toggle()
            rebuild(animated: true)
        case .more(let section, _):
            Theme.Haptics.selection()
            showsAll.insert(section)
            rebuild(animated: true)
        case .answer: onAnswer?()
        case .live(let live, _, _): onStep?(live.stepID)
        case .moment(let moment, _, _): onStep?(moment.stepID)
        case .trouble(let trouble): onStep?(trouble.stepID)
        case .change(let change): onStep?(change.stepID)
        case .check(let check): onStep?(check.stepID)
        case .hero, .ask, .facts, .heading: break
        }
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let path = indexPaths.first, let id = source.itemIdentifier(for: path),
            let words = items[id]?.quotable
        else { return nil }
        return UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [
                UIAction(title: NeuralReading.replyLabel, image: UIImage(systemName: "arrowshape.turn.up.left")) {
                    [weak self] _ in
                    self?.onReply?(words)
                },
                UIAction(title: NeuralReading.copyLabel, image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                    self?.onCopy?(words)
                },
            ])
        }
    }

    /// The ids on the page, in order, for the checks.
    var shownIDs: [String] { source.snapshot().itemIdentifiers }
}
