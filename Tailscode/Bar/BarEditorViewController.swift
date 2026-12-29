import MidgarCore
import TailscodeCore
import UIKit

/// The bar over a message box, taken apart: its pills as they stand, held and dragged into order, and under them
/// everything it could hold besides, a press away. A pill that is pressed flies to where it goes, and the bar
/// behind the sheet is the new one at once.
@MainActor
final class BarEditorViewController: UIViewController, UICollectionViewDelegate {
    private enum Section: Hashable {
        case bar, said, group(BarButton.Group)
    }

    private enum Entry: Hashable {
        /// A pill of the bar or one it could hold, by its id, so the same one moves between the two.
        case pill(String)
        case say(String)
        case ownWords
        case hint
    }

    private var surface: BarSurface
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Entry>!
    private lazy var pick = UISegmentedControl(items: BarSurface.allCases.map(\.title))
    /// Whether a dragged pill is being put down.
    private var isLanding = false
    private weak var lifted: BarPillCell? {
        didSet {
            oldValue?.isLifted = false
            lifted?.isLifted = true
        }
    }
    private static let gap: CGFloat = 8
    private static let inset = Theme.Spacing.m
    /// The air at the two sides of a line of the bar's own pills, which is what no pill may be wider than the rest of.
    static let sides = 2 * (Theme.Spacing.l + inset)

    static func present(_ surface: BarSurface, from presenter: UIViewController) {
        Theme.Haptics.tap()
        let host = UINavigationController(rootViewController: BarEditorViewController(surface))
        host.modalPresentationStyle = .pageSheet
        host.sheetPresentationController?.detents = [.medium(), .large()]
        host.sheetPresentationController?.selectedDetentIdentifier = .large
        host.sheetPresentationController?.prefersGrabberVisible = true
        presenter.present(host, animated: true)
    }

    init(_ surface: BarSurface) {
        self.surface = surface
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var bar: ComposerBar { ComposerBarStore.bar(on: surface) }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = BarPillMenu.editTitle
        view.backgroundColor = Theme.Color.groupedBackground
        pick.selectedSegmentIndex = BarSurface.allCases.firstIndex(of: surface) ?? 0
        pick.addAction(UIAction { [weak self] _ in self?.turn() }, for: .valueChanged)
        navigationItem.titleView = pick
        if presentingViewController != nil {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
            navigationItem.leftBarButtonItem = resetItem
        } else {
            navigationItem.rightBarButtonItem = resetItem
        }
        explain(.composer)
        configureCollection()
        configureDataSource()
        show(animated: false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(barChanged), name: ComposerBarStore.didChange, object: nil)
    }

    private lazy var resetItem = UIBarButtonItem(
        title: Localized.text("Reset"), primaryAction: UIAction { [weak self] _ in self?.askToReset() })

    @objc private func barChanged() {
        guard !isLanding else { return }
        show(animated: true)
    }

    private func turn() {
        surface = BarSurface.allCases[pick.selectedSegmentIndex]
        Theme.Haptics.selection()
        show(animated: false)
    }

    private func askToReset() {
        let sheet = UIAlertController(
            title: nil, message: Localized.text("The bar goes back to what it held at first. Your own words on it are removed."),
            preferredStyle: .actionSheet)
        sheet.addAction(
            UIAlertAction(title: Localized.text("Reset"), style: .destructive) { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.success()
                ComposerBarStore.reset(self.surface)
            })
        sheet.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceItem = resetItem
        present(sheet, animated: true)
    }
}

extension BarEditorViewController {
    private func configureCollection() {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, _ in
            guard let source = self?.dataSource, let section = source.sectionIdentifier(for: index) else {
                return Self.layout(of: .bar, isEmpty: true)
            }
            return Self.layout(of: section, isEmpty: source.snapshot(for: section).items == [.hint])
        }
        layout.register(BarEditorCard.self, forDecorationViewOfKind: BarEditorCard.kind)
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.delegate = self
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.22
        collectionView.addGestureRecognizer(hold)
        view.addSubview(collectionView)
    }

    /// Pills in lines as long as there is room, each as wide as what it says. A bar with none holds a sentence, which
    /// takes the whole line.
    private static func layout(of section: Section, isEmpty: Bool) -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(
            widthDimension: isEmpty ? .fractionalWidth(1) : .estimated(110), heightDimension: .estimated(38))
        let pills = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(38)),
            subitems: [NSCollectionLayoutItem(layoutSize: size)])
        pills.interItemSpacing = .fixed(gap)
        let made = NSCollectionLayoutSection(group: pills)
        made.interGroupSpacing = gap
        let side = Theme.Spacing.l
        let caption = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(20))
        guard section == .bar else {
            made.contentInsets = NSDirectionalEdgeInsets(top: gap, leading: side, bottom: Theme.Spacing.xl, trailing: side)
            made.boundarySupplementaryItems = [
                NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: caption, elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
            ]
            return made
        }
        made.contentInsets = NSDirectionalEdgeInsets(
            top: gap + inset, leading: side + inset, bottom: inset, trailing: side + inset)
        let card = NSCollectionLayoutDecorationItem.background(elementKind: BarEditorCard.kind)
        card.contentInsets = NSDirectionalEdgeInsets(top: gap, leading: side, bottom: 0, trailing: side)
        made.decorationItems = [card]
        return made
    }

    private func configureDataSource() {
        let pill = UICollectionView.CellRegistration<BarPillCell, Entry> { [weak self] cell, path, entry in
            self?.dress(cell, as: entry, in: self?.dataSource.sectionIdentifier(for: path.section) ?? .bar)
        }
        let hint = UICollectionView.CellRegistration<UICollectionViewListCell, Entry> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = Localized.text("Nothing on the bar. Press a pill below to put it here.")
            content.textProperties.font = .preferredFont(forTextStyle: .subheadline)
            content.textProperties.color = Theme.Color.secondaryLabel
            content.directionalLayoutMargins = .zero
            cell.contentConfiguration = content
            cell.backgroundConfiguration = .clear()
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { view, path, entry in
            entry == .hint
                ? view.dequeueConfiguredReusableCell(using: hint, for: path, item: entry)
                : view.dequeueConfiguredReusableCell(using: pill, for: path, item: entry)
        }
        let header = UICollectionView.SupplementaryRegistration<BarEditorCaption>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] caption, _, path in
            guard let self, let section = self.dataSource.sectionIdentifier(for: path.section) else { return }
            self.say(section, on: caption)
        }
        dataSource.supplementaryViewProvider = { view, _, path in
            view.dequeueConfiguredReusableSupplementary(using: header, for: path)
        }
        dataSource.reorderingHandlers.canReorderItem = { [weak self] entry in
            guard case .pill(let id) = entry else { return false }
            return self?.bar.items.contains { $0.id == id } == true
        }
        dataSource.reorderingHandlers.didReorder = { [weak self] move in
            guard let self else { return }
            let ids = move.finalSnapshot.itemIdentifiers(inSection: .bar).compactMap { entry -> String? in
                if case .pill(let id) = entry { return id }
                return nil
            }
            self.keepOrder(ids)
        }
    }

    /// Keeps the order a drag left. The data source is still applying it, and takes no other snapshot until it is done.
    private func keepOrder(_ ids: [String]) {
        isLanding = true
        ComposerBarStore.update(surface) { $0.order(ids) }
        DispatchQueue.main.async { [weak self] in
            self?.isLanding = false
            self?.show(animated: false)
        }
    }

    private func say(_ section: Section, on caption: BarEditorCaption) {
        switch section {
        case .said: caption.say(Localized.text("Your own words"), after: barLine)
        case .group(let group): caption.say(group.title)
        case .bar: break
        }
    }

    /// What stands under the bar.
    private var barLine: String {
        if bar.isFull { return Localized.text("The bar is full. Take a pill off to put another on.") }
        return surface == .home
            ? Localized.text("These stand after the machine and the model. Hold a pill to drag it, press it for its options.")
            : Localized.text("Hold a pill to drag it, press it for its options. A reading shows when it has something to say, a button where it works.")
    }

    private func dress(_ cell: BarPillCell, as entry: Entry, in section: Section) {
        let isFull = section != .bar && bar.isFull
        cell.accessibilityCustomActions = nil
        switch entry {
        case .pill(let id):
            let held = bar.items.first { $0.id == id }
            guard let item = held ?? BarButton(rawValue: id).map({ BarItem($0) }) else { return }
            cell.show(
                symbol: item.symbol, title: item.title, end: held == nil ? .putOn : .takeOff, isIcon: item.isIcon, isOut: isFull)
            cell.accessibilityIdentifier = "bar.editor." + id
            cell.onEnd = { [weak self] in self?.takeOff(id) }
            if held != nil { cell.accessibilityCustomActions = spokenActions(on: id) }
        case .say(let words): cell.show(symbol: "quote.bubble", title: words, end: .putOn, isOut: isFull)
        case .ownWords: cell.show(symbol: "text.bubble", title: Localized.text("Write your own…"), end: .write, isOut: isFull)
        case .hint: break
        }
    }

    /// What a drag and the mark at the pill's end do, for a finger that finds neither.
    private func spokenActions(on id: String) -> [UIAccessibilityCustomAction] {
        func move(_ title: String, by step: Int) -> UIAccessibilityCustomAction {
            UIAccessibilityCustomAction(name: title) { [weak self] _ in self?.move(id, by: step) ?? false }
        }
        return [
            UIAccessibilityCustomAction(name: Localized.text("Take off the bar")) { [weak self] _ in
                self?.takeOff(id)
                return true
            },
            move(Localized.text("Move earlier"), by: -1), move(Localized.text("Move later"), by: 1),
        ]
    }

    private func move(_ id: String, by step: Int) -> Bool {
        var ids = bar.shown(on: surface).map(\.id)
        guard let from = ids.firstIndex(of: id), ids.indices.contains(from + step) else { return false }
        ids.swapAt(from, from + step)
        ComposerBarStore.update(surface) { $0.order(ids) }
        return true
    }

    private func show(animated: Bool) {
        let bar = bar, shown = bar.shown(on: surface)
        var snapshot = NSDiffableDataSourceSnapshot<Section, Entry>()
        snapshot.appendSections([.bar])
        snapshot.appendItems(shown.isEmpty ? [.hint] : shown.map { .pill($0.id) })
        snapshot.appendSections([.said])
        snapshot.appendItems([.ownWords] + OftenSaid.offers(beside: bar).map { .say($0) })
        for group in BarButton.Group.allCases {
            let rest = BarButton.offered(on: surface, in: group).filter { !bar.holds($0) }
            guard !rest.isEmpty else { continue }
            snapshot.appendSections([.group(group)])
            snapshot.appendItems(rest.map { .pill($0.rawValue) })
        }
        let standing = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { standing.contains($0) && $0 != .hint })
        let moves = animated && !UIAccessibility.isReduceMotionEnabled
        dataSource.apply(snapshot, animatingDifferences: moves) { [weak self] in self?.sayBarLine() }
        resetItem.isEnabled = bar != ComposerBar(on: surface)
    }

    /// The line under the bar says whether it is full, and a snapshot leaves the captions of a section that stays alone.
    private func sayBarLine() {
        guard let section = dataSource.index(for: .said) else { return }
        let caption = collectionView.supplementaryView(
            forElementKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section))
        (caption as? BarEditorCaption).map { say(.said, on: $0) }
    }
}

extension BarEditorViewController {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        collectionView.deselectItem(at: path, animated: true)
        guard let entry = dataSource.itemIdentifier(for: path), let cell = collectionView.cellForItem(at: path) else { return }
        switch entry {
        case .pill(let id):
            if let item = bar.items.first(where: { $0.id == id }) { return askAbout(item, at: cell) }
            BarButton(rawValue: id).map { putOn(BarItem($0)) }
        case .say(let words): putOn(BarItem(words: words, sends: surface == .chat))
        case .ownWords: bar.isFull ? refuse() : askForWords(nil)
        case .hint: break
        }
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt path: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: path) != .hint
    }

    /// A pill is dragged among the bar's own and nowhere else.
    func collectionView(
        _ collectionView: UICollectionView, targetIndexPathForMoveOfItemFromOriginalIndexPath original: IndexPath,
        atCurrentIndexPath current: IndexPath, toProposedIndexPath proposed: IndexPath
    ) -> IndexPath {
        proposed.section == original.section ? proposed : current
    }

    private func putOn(_ item: BarItem) {
        guard !bar.isFull else { return refuse() }
        Theme.Haptics.land(strength: 0.4)
        ComposerBarStore.update(surface) { $0.add(item) }
        UIAccessibility.post(notification: .announcement, argument: Localized.text("%@ is on the bar.", item.title))
    }

    private func takeOff(_ id: String) {
        Theme.Haptics.tap()
        ComposerBarStore.update(surface) { $0.remove(id) }
    }

    private func refuse() {
        Theme.Haptics.warning()
        UIAccessibility.post(notification: .announcement, argument: barLine)
    }

    @objc private func held(_ hold: UILongPressGestureRecognizer) {
        let point = hold.location(in: collectionView)
        switch hold.state {
        case .began:
            guard let path = collectionView.indexPathForItem(at: point), collectionView.beginInteractiveMovementForItem(at: path)
            else { return }
            lifted = collectionView.cellForItem(at: path) as? BarPillCell
            Theme.Haptics.hold()
        case .changed: collectionView.updateInteractiveMovementTargetPosition(point)
        case .ended:
            guard lifted != nil else { return }
            collectionView.endInteractiveMovement()
            lifted = nil
            Theme.Haptics.step()
        default:
            collectionView.cancelInteractiveMovement()
            lifted = nil
        }
    }

    /// What can be changed about a pill on the bar: how it looks, what its words do, and whether it is there.
    private func askAbout(_ item: BarItem, at cell: UICollectionViewCell) {
        let sheet = UIAlertController(title: item.title, message: nil, preferredStyle: .actionSheet)
        func offer(_ title: String, _ style: UIAlertAction.Style = .default, _ act: @escaping (BarEditorViewController) -> Void) {
            sheet.addAction(UIAlertAction(title: title, style: style) { [weak self] _ in self.map(act) })
        }
        func change(_ change: @escaping (inout BarItem) -> Void) -> (BarEditorViewController) -> Void {
            { editor in
                Theme.Haptics.selection()
                ComposerBarStore.update(editor.surface) { $0.change(item.id, change) }
            }
        }
        if item.words == nil {
            offer(item.isIcon ? Localized.text("Icon and name") : Localized.text("Icon only"), .default, change { $0.isIcon.toggle() })
        } else {
            offer(Localized.text("Edit the words")) { $0.askForWords(item) }
            if surface == .chat {
                offer(
                    item.sends ? Localized.text("Write in the box instead of sending") : Localized.text("Send at a press"),
                    .default, change { $0.sends.toggle() })
            }
        }
        offer(Localized.text("Take off the bar"), .destructive) { $0.takeOff(item.id) }
        sheet.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = cell
        sheet.popoverPresentationController?.sourceRect = cell.bounds
        present(sheet, animated: true)
    }

    /// Asks for the words of a new pill, or for new words on `item`. A chat's pill can say them at once or put them
    /// in the box; Home's puts them in the box, because a send there starts a chat somewhere.
    private func askForWords(_ item: BarItem?) {
        let asker = UIAlertController(
            title: Localized.text("Your own words"),
            message: Localized.text("A message, the start of one, or a command such as /review."), preferredStyle: .alert)
        asker.addTextField { field in
            field.text = item?.words
            field.autocapitalizationType = .none
            field.smartDashesType = .no
            field.smartQuotesType = .no
            field.clearButtonMode = .whileEditing
        }
        func offer(_ title: String, _ sends: Bool) {
            asker.addAction(
                UIAlertAction(title: title, style: .default) { [weak self, weak asker] _ in
                    self?.keep(asker?.textFields?.first?.text ?? "", sends: sends, in: item)
                })
        }
        if item != nil {
            offer(Localized.text("Save"), item?.sends == true)
        } else if surface == .chat {
            offer(Localized.text("Send at a press"), true)
            offer(Localized.text("Write in the box"), false)
        } else {
            offer(Localized.text("Add"), false)
        }
        asker.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        present(asker, animated: true)
    }

    private func keep(_ text: String, sends: Bool, in item: BarItem?) {
        let words = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ComposerBar.longestWords))
        guard !words.isEmpty else { return }
        guard let item else { return putOn(BarItem(words: words, sends: sends)) }
        Theme.Haptics.selection()
        ComposerBarStore.update(surface) { $0.change(item.id) { $0.words = words } }
    }
}
