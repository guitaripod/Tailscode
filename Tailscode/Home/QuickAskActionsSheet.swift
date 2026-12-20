import CodingAgentKit
import GameController
import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// The quick ask's actions on the phone: the desktop's own list, summoned over the box rather than
/// strewn above it.
///
/// It stays out of the way until it is asked for — the bolt on the bar, or ⌘K — and then it is one
/// sheet: a search field, a paste button that hands over what was copied without the system's
/// paste alert, and one list read top to bottom in the order the desktop draws it (what was copied
/// and its errands, the person's actions, what was already asked here). With words in the box the
/// list is the verbs for those words. A row is one touch: the words land in the box and the sheet
/// is gone; an action that hands on a chat asks which one in the same sheet first.
@MainActor
final class QuickAskActionsSheet: UIViewController, UICollectionViewDelegate, UISearchTextFieldDelegate {
    /// What the sheet lists from, read again whenever the list changes under it.
    struct Reading {
        let abilities: ModelAbilities
        let typed: String
        let recents: [SessionEntry]
        let entries: [SessionEntry]
        let aimWords: (QuickAskActionAim) -> String?
    }

    /// An action picked, with what the sheet gathered for it.
    struct Pick {
        let action: QuickAskAction
        var fill: QuickAskFill
        var copied: PhoneClipboard.Holding?
    }

    var onPick: ((Pick) -> Void)?
    var onRecent: ((SessionEntry) -> Void)?
    var onRefresh: (() async -> Void)?

    private let read: () -> Reading
    private var reading: Reading
    private var copied: (card: QuickAskCopied, holding: PhoneClipboard.Holding)?
    private var awaitingChat: Pick?
    private var sections: [QuickAskMenuSection] = []
    private var items: [String: QuickAskMenuItem] = [:]
    private var shownOrder: [String] = []
    private var handedOver = false

    private let titleLabel = UILabel()
    private let sourceLabel = UILabel()
    private let search = UISearchTextField()
    private lazy var paste = UIPasteControl(configuration: Self.pasteLook)
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<String, String>!

    init(reading: @escaping () -> Reading) {
        read = reading
        self.reading = reading()
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        if let sheet = sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
            sheet.prefersEdgeAttachedInCompactHeight = true
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        pasteConfiguration = UIPasteConfiguration(
            acceptableTypeIdentifiers: [UTType.url, .plainText, .image, .item].map(\.identifier))
        buildHeader()
        buildList()
        render()
        NotificationCenter.default.addObserver(
            self, selector: #selector(actionsChanged), name: QuickAskActions.didChange, object: nil)
        Task { [weak self] in
            await self?.onRefresh?()
            self?.reread()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if GCKeyboard.coalesced != nil { search.becomeFirstResponder() }
    }

    private static var pasteLook: UIPasteControl.Configuration {
        let look = UIPasteControl.Configuration()
        look.displayMode = .iconAndLabel
        look.cornerStyle = .capsule
        look.baseBackgroundColor = Theme.Color.accent
        look.baseForegroundColor = Theme.Color.onAccent
        return look
    }

    private func buildHeader() {
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = Theme.Color.label
        titleLabel.accessibilityTraits = .header
        sourceLabel.font = Theme.Ramp.font(.sectionLabel)
        sourceLabel.adjustsFontForContentSizeCategory = true
        sourceLabel.textColor = Theme.Color.tertiaryLabel
        sourceLabel.numberOfLines = 2
        let words = UIStackView(arrangedSubviews: [titleLabel, sourceLabel])
        words.axis = .vertical
        words.spacing = 2
        paste.target = self
        paste.setContentCompressionResistancePriority(.required, for: .horizontal)
        paste.setContentHuggingPriority(.required, for: .horizontal)
        let top = UIStackView(arrangedSubviews: [words, paste])
        top.alignment = .center
        top.spacing = Theme.Spacing.m

        search.placeholder = String(localized: "Find an action")
        search.delegate = self
        search.returnKeyType = .go
        search.autocorrectionType = .no
        search.addAction(UIAction { [weak self] _ in self?.render() }, for: .editingChanged)

        let header = UIStackView(arrangedSubviews: [top, search])
        header.axis = .vertical
        header.spacing = Theme.Spacing.m
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.xl),
            header.leadingAnchor.constraint(equalTo: view.readableContentGuide.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.readableContentGuide.trailingAnchor),
            paste.heightAnchor.constraint(equalToConstant: 36),
        ])
        headerBottom = header.bottomAnchor
    }

    private var headerBottom: NSLayoutYAxisAnchor!

    private func buildList() {
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        collectionView = UICollectionView(
            frame: .zero,
            collectionViewLayout: UICollectionViewCompositionalLayout.readableList(using: config))
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.keyboardDismissMode = .onDrag
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        let refresh = UIRefreshControl()
        refresh.addAction(
            UIAction { [weak self, weak refresh] _ in
                Task {
                    await self?.onRefresh?()
                    self?.reread()
                    refresh?.endRefreshing()
                }
            }, for: .valueChanged)
        collectionView.refreshControl = refresh
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: headerBottom, constant: Theme.Spacing.s),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let cell = UICollectionView.CellRegistration<SurfaceListCell, String> {
            [weak self] cell, _, id in
            guard let self, let item = self.items[id] else { return }
            self.configure(cell, item)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            guard let self, let section = self.shownSection(at: indexPath.section) else { return }
            var content = UIListContentConfiguration.groupedHeader()
            content.text = section.title == self.titleLabel.text ? nil : section.title
            content.secondaryText = section.note
            content.secondaryTextProperties.numberOfLines = 2
            content.secondaryTextProperties.color = Theme.Color.secondaryLabel
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.groupedFooter()
            content.text = self?.footerText(for: indexPath.section)
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
    }

    @objc private func actionsChanged() { reread() }

    /// What was pasted and never used goes with the sheet: its copies of the files are the
    /// sheet's own.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil, !handedOver else { return }
        copied?.holding.release()
        copied = nil
    }

    private func reread() {
        reading = read()
        if let held = copied {
            copied =
                QuickAskClipboard.card(
                    holding: held.card.holding, fingerprint: held.card.fingerprint,
                    abilities: reading.abilities
                ).map { ($0, held.holding) }
        }
        render()
    }

    /// The list for the box as it is: a chat to choose while an action waits on one, the verbs
    /// for typed words, or everything an empty box can start — each narrowed by the search.
    private func render() {
        let typed = !reading.typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let starters = QuickAskStarters.offered(for: reading.abilities)
        if awaitingChat != nil {
            titleLabel.text = QuickAskMenuWords.whichChat
            sections = QuickAskMenu.sessions(
                QuickAskSessionReference.candidates(among: reading.entries))
        } else if typed && copied == nil {
            titleLabel.text = QuickAskMenuWords.verbs
            sections = QuickAskMenu.verbs(starters, aimWords: reading.aimWords)
        } else {
            titleLabel.text = QuickAskMenuWords.actions
            sections = QuickAskMenu.sections(
                copied: copied?.card, starters: starters, later: [], recents: reading.recents,
                aimWords: reading.aimWords)
        }
        sourceLabel.text = QuickAskActionsMirror.line()
        let query = (search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        sections = sections.compactMap { section in
            let kept = section.items.filter { item in
                if case .newAction = item.kind { return false }
                return query.isEmpty || Self.matches(item, query)
            }
            guard !kept.isEmpty else { return nil }
            return QuickAskMenuSection(
                id: section.id, title: section.title, note: section.note, items: kept)
        }
        items = Dictionary(
            QuickAskMenu.items(sections).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        shownOrder = QuickAskMenu.items(sections).map(\.id)
        var snapshot = NSDiffableDataSourceSnapshot<String, String>()
        for section in sections {
            snapshot.appendSections([section.id])
            snapshot.appendItems(section.items.map(\.id), toSection: section.id)
        }
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: view.window != nil)
    }

    private static func matches(_ item: QuickAskMenuItem, _ query: String) -> Bool {
        [item.title, item.detail, item.action?.prompt ?? "", item.badge ?? ""]
            .contains { $0.localizedStandardContains(query) }
    }

    private func shownSection(at index: Int) -> QuickAskMenuSection? {
        sections.indices.contains(index) ? sections[index] : nil
    }

    private func footerText(for index: Int) -> String? {
        guard index == sections.count - 1 else { return nil }
        let unread = QuickAskActions.unreadable
        guard unread > 0 else { return nil }
        return unread == 1
            ? String(localized: "1 entry in quick-actions.json could not be read")
            : String(localized: "\(unread) entries in quick-actions.json could not be read")
    }

    private func configure(_ cell: SurfaceListCell, _ item: QuickAskMenuItem) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = item.title
        content.secondaryText = item.detail.isEmpty ? nil : item.detail
        content.secondaryTextProperties.color = Theme.Color.secondaryLabel
        content.secondaryTextProperties.numberOfLines = 2
        content.textToSecondaryTextVerticalPadding = 2
        content.image = ActionFace.image(symbol: item.symbol, glyph: item.glyph)
        content.imageProperties.tintColor = Theme.Color.accent
        content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
        cell.contentConfiguration = content
        var accessories: [UICellAccessory] = []
        if let badge = item.badge, !badge.isEmpty {
            accessories.append(
                .label(text: badge, options: .init(tintColor: Theme.Color.tertiaryLabel, font: Theme.Ramp.font(.sectionLabel))))
        }
        if item.action?.sends == true {
            let sends = UIImageView(
                image: UIImage(
                    systemName: "paperplane.fill",
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
            sends.tintColor = Theme.Color.tertiaryLabel
            sends.accessibilityLabel = String(localized: "Sends at once")
            accessories.append(
                .customView(configuration: .init(customView: sends, placement: .trailing())))
        }
        cell.accessories = accessories
        cell.accessibilityTraits = .button
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath), let item = items[id] else { return }
        run(item)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard let first = shownOrder.first.flatMap({ items[$0] }) else { return false }
        run(first)
        return false
    }

    override var keyCommands: [UIKeyCommand]? {
        (1...9).map { digit in
            UIKeyCommand(
                action: #selector(pickDigit(_:)), input: "\(digit)", modifierFlags: .command,
                propertyList: digit)
        }
    }

    @objc private func pickDigit(_ command: UIKeyCommand) {
        guard let digit = command.propertyList as? Int, shownOrder.count >= digit,
            let item = items[shownOrder[digit - 1]]
        else { return }
        run(item)
    }

    private func run(_ item: QuickAskMenuItem) {
        Theme.Haptics.tap()
        switch item.kind {
        case .starter(let starter):
            start(Pick(action: starter.action, fill: typedFill(), copied: nil))
        case .errand(let errand):
            handedOver = true
            start(Pick(action: errand.action, fill: typedFill(), copied: copied?.holding))
        case .recent(let entry):
            dismiss(animated: true) { [onRecent] in onRecent?(entry) }
        case .session(let entry):
            guard var pick = awaitingChat else { return }
            pick.fill.session = QuickAskSessionReference.words(for: entry)
            hand(pick)
        case .later, .newAction:
            break
        }
    }

    private func typedFill() -> QuickAskFill {
        let typed = reading.typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return QuickAskFill(typed: typed.isEmpty ? nil : typed)
    }

    private func start(_ pick: Pick) {
        guard pick.action.gathers.contains(.session) else { return hand(pick) }
        awaitingChat = pick
        search.text = nil
        render()
    }

    private func hand(_ pick: Pick) {
        dismiss(animated: true) { [onPick] in onPick?(pick) }
    }

    /// The paste button's delivery: read now, with no alert, because the person pressed it.
    override func paste(itemProviders: [NSItemProvider]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let words = await Self.words(in: itemProviders)
            let things = itemProviders.filter { PhoneClipboard.shape(of: $0) != .words }
            let held = await PhoneClipboard.read(things)
            var offer = held.offer
            offer.text = words
            let holding = PhoneClipboard.Holding(offer: offer, notices: held.notices, folder: held.folder)
            guard let read = QuickAskClipboard.holding(of: offer),
                let card = QuickAskClipboard.card(
                    holding: read.holding, fingerprint: read.fingerprint,
                    abilities: self.reading.abilities)
            else {
                holding.release()
                Theme.Haptics.selection()
                self.sourceLabel.text = String(localized: "Nothing here can work with what was copied.")
                return
            }
            if !self.handedOver { self.copied?.holding.release() }
            self.handedOver = false
            self.copied = (card, holding)
            self.awaitingChat = nil
            self.search.text = nil
            Theme.Haptics.success()
            self.render()
            self.collectionView.setContentOffset(.zero, animated: true)
        }
    }

    private static func loadWords(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { done in
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    done.resume(returning: url?.absoluteString)
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    done.resume(returning: text)
                }
            } else {
                done.resume(returning: nil)
            }
        }
    }

    private static func words(in providers: [NSItemProvider]) async -> String? {
        for provider in providers where PhoneClipboard.shape(of: provider) == .words {
            if let text = await loadWords(from: provider), !text.isEmpty { return text }
        }
        return nil
    }
}

/// A row's mark: the action's symbol, or for one written on a desktop that named only a glyph,
/// the glyph itself, drawn once at the size a symbol stands.
@MainActor
enum ActionFace {
    private static var drawn: [String: UIImage] = [:]

    static func image(symbol: String, glyph: String) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        let fallback = symbol == "sparkle" && glyph != "✦" && !glyph.isEmpty
        if !fallback, let image = UIImage(systemName: symbol, withConfiguration: config) {
            return image
        }
        if let kept = drawn[glyph] { return kept }
        let font = UIFont.systemFont(ofSize: 18, weight: .medium)
        let text = NSAttributedString(string: glyph, attributes: [.font: font])
        let size = CGSize(width: 24, height: 24)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let bounds = text.boundingRect(with: size, options: .usesLineFragmentOrigin, context: nil)
            text.draw(at: CGPoint(x: (size.width - bounds.width) / 2, y: (size.height - bounds.height) / 2))
        }.withRenderingMode(.alwaysTemplate)
        drawn[glyph] = image
        return image
    }
}
