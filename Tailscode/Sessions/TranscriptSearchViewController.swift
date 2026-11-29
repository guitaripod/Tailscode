import CodingAgentKit
import TailscodeCore
import UIKit

/// What was actually said, everywhere.
///
/// The list above this one matches titles, which is instant and local and misses everything that
/// matters: the answer, the diff, the command that finally worked. Submitting the query asks every
/// connected server at once and lands here, one ranked list rather than a pile per machine.
///
/// It states its own coverage rather than implying it. A result screen is read as an absence, and
/// an absence is read as an answer, so a server that could only be matched on titles, gave up
/// early, or never replied is named under the results instead of quietly contributing nothing.
@MainActor
final class TranscriptSearchViewController: UIViewController {
    /// The two lists a search fills: what shipped that says the words, then where they were said.
    enum Section: Int, Hashable {
        case shipped
        case said
    }

    enum Item: Hashable {
        case offer(String)
        case shipped(ShippedSearch.Row, namesServer: Bool)
        case said(TranscriptSearch.Row)
    }

    private let query: String
    private let sources: [TranscriptSearch.Source]
    private let onOpen: (String, String) -> Void
    private let staged: ShippedDemo.State?

    private var board: TranscriptSearch.Board?
    private var shippedBoard: ShippedDesk.Board?
    private var shippedOffer: YourModelCandidate?
    private var shippedReading: String?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private let spinner = ActivityBadgeView(pointSize: 16)
    private var searchTask: Task<Void, Never>?
    private var shippedTask: Task<Void, Never>?

    /// - Parameter staged: one state of the Shipped section drawn with nothing real in it, for a
    ///   picture and a check. Nil asks the servers.
    init(
        query: String, sources: [TranscriptSearch.Source], staged: ShippedDemo.State? = nil,
        onOpen: @escaping (String, String) -> Void
    ) {
        self.query = query
        self.sources = sources
        self.staged = staged
        self.onOpen = onOpen
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        searchTask?.cancel()
        shippedTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "“\(query)”"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        configureCollectionView()
        configureDataSource()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        if let staged {
            let scene = ShippedDemo.scene(staged, query: query)
            board = TranscriptSearch.Board(query: query, rows: [], outcomes: [])
            shippedBoard = scene.board
            shippedReading = scene.reading
            shippedOffer = scene.offer
            applySnapshot()
            return
        }
        spinner.working(true, spoken: String(localized: "Searching the transcripts"))
        run()
        runShippedSearch()
    }

    private func run() {
        let query = query
        let sources = sources
        searchTask = Task { [weak self] in
            let found = await TranscriptSearch.run(query: query, sources: sources)
            guard !Task.isCancelled else { return }
            self?.board = found
            self?.spinner.working(false)
            self?.applySnapshot()
        }
    }

    /// What shipped that says the words, asked beside the search and shown above it. The ledgers
    /// are held on this device, so these rows are there before the first server has answered the
    /// search under them; the person's own model, when one may be asked, then puts the commit
    /// they mean first.
    private func runShippedSearch() {
        let query = query
        let asked = sources.map {
            ShippedSearch.Source(profileID: $0.profileID, name: $0.name, backend: $0.backend)
        }
        shippedTask = Task { [weak self] in
            let board = await ShippedDesk.shared.board(query: query, sources: asked)
            guard !Task.isCancelled else { return }
            let writer = board.rows.count > 1 ? ShippedDesk.shared.writer : nil
            self?.showShipped(board, reading: writer.map { $0.label ?? $0.model })
            if writer != nil {
                let ranked = await ShippedDesk.shared.ranked(board)
                guard !Task.isCancelled else { return }
                self?.showShipped(ranked ?? board, reading: nil)
                return
            }
            guard board.rows.count > 1, YourModelStore.current() == nil else { return }
            let offer = await ShippedDesk.shared.offer(
                places: YourModelSurvey.places(
                    profiles: ConnectionController.shared.profiles,
                    painting: ImageGenDoor.current().endpoint, thisDevice: false))
            guard !Task.isCancelled, let offer else { return }
            self?.shippedOffer = offer
            self?.applySnapshot()
        }
    }

    private func showShipped(_ board: ShippedDesk.Board, reading: String?) {
        shippedBoard = board
        shippedReading = reading
        applySnapshot()
    }

    /// Files the offered model as the person's and has it read the results that are already up.
    private func acceptShippedOffer() {
        guard let board = shippedBoard, let candidate = shippedOffer else { return }
        Theme.Haptics.tap()
        ShippedDesk.shared.accept(candidate)
        shippedOffer = nil
        showShipped(board, reading: candidate.label)
        shippedTask = Task { [weak self] in
            let ranked = await ShippedDesk.shared.ranked(board)
            guard !Task.isCancelled else { return }
            self?.showShipped(ranked ?? board, reading: nil)
        }
    }

    private func declineShippedOffer() {
        ShippedSetting.declineOffer()
        shippedOffer = nil
        applySnapshot()
    }

    /// The commits to draw: none while nothing is known, where no server can say what shipped, and
    /// where nothing matched.
    private var shippedShown: [ShippedSearch.Row] {
        guard let shippedBoard, shippedBoard.answers else { return [] }
        return Array(shippedBoard.rows.prefix(ShippedSearch.rowLimit))
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        let shipped = shippedShown
        if !shipped.isEmpty {
            let namesServer = Set(sources.map(\.profileID)).count > 1 || staged != nil
            snapshot.appendSections([.shipped])
            if let shippedOffer {
                snapshot.appendItems([.offer(ShippedWords.offer(shippedOffer))], toSection: .shipped)
            }
            snapshot.appendItems(
                shipped.map { .shipped($0, namesServer: namesServer) }, toSection: .shipped)
        }
        if let rows = board?.rows, !rows.isEmpty {
            snapshot.appendSections([.said])
            snapshot.appendItems(rows.map(Item.said), toSection: .said)
        }
        dataSource.apply(snapshot, animatingDifferences: false)
        for section in snapshot.sectionIdentifiers { refreshHeader(of: section, in: snapshot) }
        updateEmptyState()
    }

    /// A heading already on screen is told its new words: who is reading the rows changes while
    /// the rows under it do not.
    private func refreshHeader(
        of section: Section, in snapshot: NSDiffableDataSourceSnapshot<Section, Item>
    ) {
        guard let index = snapshot.indexOfSection(section),
            let header = collectionView.supplementaryView(
                forElementKind: UICollectionView.elementKindSectionHeader,
                at: IndexPath(item: 0, section: index)) as? ShippedHeaderView
        else { return }
        configure(header, for: section)
    }

    private func configure(_ header: ShippedHeaderView, for section: Section) {
        switch section {
        case .shipped:
            guard let shippedBoard else { return }
            header.configure(
                title: ShippedWords.header(
                    count: shippedShown.count, total: shippedBoard.total,
                    closest: shippedBoard.closest),
                note: shippedNote(shippedBoard))
        case .said:
            header.configure(title: String(localized: "Said"), note: nil)
        }
    }

    private func shippedNote(_ board: ShippedDesk.Board) -> String? {
        if let shippedReading { return ShippedWords.reading(shippedReading) }
        if case .ranked(let writer, let place) = board.ranking {
            return ShippedWords.ranked(by: writer, place: place)
        }
        return nil
    }

    private func updateEmptyState() {
        guard let board, board.isEmpty, shippedShown.isEmpty else {
            contentUnavailableConfiguration = nil
            return
        }
        var config = UIContentUnavailableConfiguration.empty()
        config.image = UIImage(systemName: "text.magnifyingglass")
        config.text = String(localized: "Nothing said “\(query)”")
        config.secondaryText =
            TranscriptSearch.caveat(for: board)
            ?? String(localized: "Every server was searched, all the way through.")
        contentUnavailableConfiguration = config
    }

    private func configureCollectionView() {
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        let layout = UICollectionViewCompositionalLayout.readableList(using: config)
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        view.addSubview(collectionView)
    }

    private func configureDataSource() {
        let said = UICollectionView.CellRegistration<
            TranscriptSearchCell, TranscriptSearch.Row
        > { cell, _, row in cell.configure(row) }
        let shipped = UICollectionView.CellRegistration<ShippedSearchCell, ShippedSearchCell.Model> {
            cell, _, model in cell.configure(model)
        }
        let offer = UICollectionView.CellRegistration<ShippedOfferCell, String> {
            [weak self] cell, _, text in
            cell.configure(text: text) { accepted in
                if accepted { self?.acceptShippedOffer() } else { self?.declineShippedOffer() }
            }
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            view, indexPath, item in
            switch item {
            case .said(let row):
                return view.dequeueConfiguredReusableCell(using: said, for: indexPath, item: row)
            case .shipped(let row, let namesServer):
                return view.dequeueConfiguredReusableCell(
                    using: shipped, for: indexPath,
                    item: ShippedSearchCell.Model(row: row, namesServer: namesServer))
            case .offer(let text):
                return view.dequeueConfiguredReusableCell(using: offer, for: indexPath, item: text)
            }
        }
        let header = UICollectionView.SupplementaryRegistration<ShippedHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            guard let self, let section = self.dataSource.sectionIdentifier(for: indexPath.section)
            else { return }
            self.configure(view, for: section)
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, indexPath in
            var content = view.defaultContentConfiguration()
            switch self?.dataSource.sectionIdentifier(for: indexPath.section) {
            case .shipped: content.text = self?.shippedBoard?.caveat
            case .said: content.text = self?.board.flatMap(TranscriptSearch.caveat)
            case nil: content.text = nil
            }
            content.textProperties.font = Theme.Ramp.font(.panelDetail)
            content.textProperties.color = Theme.Color.secondaryLabel
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { view, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? view.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
                : view.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
    }
}

extension TranscriptSearchViewController: UICollectionViewDelegate {
    func collectionView(
        _ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath
    ) -> Bool {
        if case .offer = dataSource.itemIdentifier(for: indexPath) { return false }
        return true
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .said(let row):
            Theme.Haptics.tap()
            onOpen(row.profileID, row.sessionID)
        case .shipped(let row, _):
            Theme.Haptics.tap()
            onOpen(row.profileID, row.sessionID)
        case .offer, nil:
            return
        }
    }
}

/// One conversation the words were found in: what it is, where it lives, and the places it said
/// them — each quoted under the register it was in, so an answer, a thought and a shell command
/// are told apart at a glance rather than read for.
final class TranscriptSearchCell: UICollectionViewListCell {
    private let titleLabel = UILabel()
    private let whereLabel = UILabel()
    private let quotes = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        titleLabel.textColor = Theme.Color.label
        titleLabel.numberOfLines = 1

        whereLabel.font = Theme.Ramp.font(.panelFootnote)
        whereLabel.textColor = Theme.Color.secondaryLabel
        whereLabel.numberOfLines = 1

        quotes.axis = .vertical
        quotes.spacing = 2

        let column = UIStackView(arrangedSubviews: [titleLabel, whereLabel, quotes])
        column.axis = .vertical
        column.spacing = 3
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.s),
            column.bottomAnchor.constraint(
                equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.s),
        ])
        accessories = [.disclosureIndicator()]
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ row: TranscriptSearch.Row) {
        titleLabel.text = SessionListViewController.displayTitle(row.title)
        whereLabel.text =
            ([row.project, row.profileName].compactMap { $0 }
            + (row.isTitleOnly ? [String(localized: "title only")] : []))
            .joined(separator: " · ")
        quotes.arrangedSubviews.forEach {
            quotes.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for match in row.matches.prefix(3) { quotes.addArrangedSubview(Self.quote(match)) }
        if row.total > row.matches.count {
            let more = UILabel()
            more.font = Theme.Ramp.font(.panelFootnote)
            more.textColor = Theme.Color.tertiaryLabel
            more.text = String(localized: "… \(row.total - row.matches.count) more in this chat")
            quotes.addArrangedSubview(more)
        }
        accessibilityLabel = row.title
    }

    private static func quote(_ match: TranscriptMatch) -> UIView {
        let kind = UILabel()
        kind.font = Theme.Ramp.font(.metricLabel)
        kind.textColor = Theme.Color.accent
        kind.text = TranscriptSearch.label(for: match)
        kind.setContentCompressionResistancePriority(.required, for: .horizontal)

        let text = UILabel()
        text.font = Theme.Ramp.font(.panelFootnote)
        text.textColor = Theme.Color.secondaryLabel
        text.text = match.text
        text.numberOfLines = 2

        let row = UIStackView(arrangedSubviews: [kind, text])
        row.axis = .horizontal
        row.spacing = 6
        row.alignment = .top
        return row
    }
}
