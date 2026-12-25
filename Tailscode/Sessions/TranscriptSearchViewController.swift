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
        case invite
        /// A commit, by its identity: the model's pick moves the row and gives it a sentence, which
        /// is a move and a redraw of the same row, never a row taken out and another put in.
        case shipped(String)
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
    private var shippedInvites = false
    private var shippedByID: [String: ShippedSearch.Row] = [:]
    private var shippedRanked = false
    private var namesServers = false
    private var shippedLive: ShippedLive?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private let spinner = ActivityBadgeView(pointSize: 16)
    private var searchTask: Task<Void, Never>?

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
        shippedLive?.stop()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "“\(query)”"
        explain(.search)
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
            shippedInvites = staged == .invite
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
    /// search under them; the person's own model, or Apple Intelligence on this device, then puts
    /// the commit they mean first. Words already read while they were typed are not read again.
    private func runShippedSearch() {
        let asked = sources.map {
            ShippedSearch.Source(profileID: $0.profileID, name: $0.name, backend: $0.backend)
        }
        let places = YourModelSurvey.places(
            profiles: ConnectionController.shared.machines,
            painting: ImageGenDoor.current().endpoint, thisDevice: false)
        let live = ShippedLive(
            sources: { asked }, places: { places },
            deliver: { [weak self] face in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.showShipped(face) } }
            })
        shippedLive = live
        live.submit(query)
    }

    private func showShipped(_ face: ShippedLive.Face) {
        guard let shippedLive, shippedLive.isCurrent(face), face.board != nil else { return }
        shippedBoard = face.board
        shippedReading = face.reading
        shippedOffer = face.offer
        shippedInvites = face.invites
        applySnapshot()
    }

    private func answerOffer(_ yes: Bool) {
        if yes { shippedLive?.accept() } else { shippedLive?.decline() }
    }

    private func answerInvite(_ yes: Bool) {
        if yes { YourModelSetupViewController.present() } else { shippedLive?.declineInvite() }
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
            } else if shippedInvites {
                snapshot.appendItems([.invite], toSection: .shipped)
            }
            snapshot.appendItems(shipped.map { .shipped($0.id) }, toSection: .shipped)
            namesServers = namesServer
        }
        let before = shippedByID
        shippedByID = Dictionary(shipped.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let redrawn = shipped.filter { row in before[row.id].map { $0 != row } ?? false }.map { Item.shipped($0.id) }
        snapshot.reconfigureItems(redrawn.filter { dataSource.snapshot().indexOfItem($0) != nil })
        let ranked = shippedBoard.map { if case .ranked = $0.ranking { true } else { false } } ?? false
        let rose = ranked && !shippedRanked && view.window != nil && !UIAccessibility.isReduceMotionEnabled
        shippedRanked = ranked
        if let rows = board?.rows, !rows.isEmpty {
            snapshot.appendSections([.said])
            snapshot.appendItems(rows.map(Item.said), toSection: .said)
        }
        dataSource.apply(snapshot, animatingDifferences: rose)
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
                note: shippedNote(shippedBoard), reading: shippedReading != nil)
        case .said:
            header.configure(title: Localized.text("Said"), note: nil)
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
            cell.configure(text: text) { yes in self?.answerOffer(yes) }
        }
        let invite = UICollectionView.CellRegistration<ShippedOfferCell, Item> { [weak self] cell, _, _ in
            cell.configure(
                text: ShippedWords.invite, action: ShippedWords.inviteAction, hint: ShippedWords.inviteHint
            ) { yes in self?.answerInvite(yes) }
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            [weak self] view, indexPath, item in
            switch item {
            case .said(let row):
                return view.dequeueConfiguredReusableCell(using: said, for: indexPath, item: row)
            case .shipped(let id):
                guard let row = self?.shippedByID[id] else { return nil }
                return view.dequeueConfiguredReusableCell(
                    using: shipped, for: indexPath,
                    item: ShippedSearchCell.Model(row: row, namesServer: self?.namesServers ?? false))
            case .offer(let text):
                return view.dequeueConfiguredReusableCell(using: offer, for: indexPath, item: text)
            case .invite:
                return view.dequeueConfiguredReusableCell(using: invite, for: indexPath, item: item)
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
        switch dataSource.itemIdentifier(for: indexPath) {
        case .offer, .invite: return false
        default: return true
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .said(let row):
            Theme.Haptics.tap()
            onOpen(row.profileID, row.sessionID)
        case .shipped(let id):
            guard let row = shippedByID[id] else { return }
            Theme.Haptics.tap()
            onOpen(row.profileID, row.sessionID)
        case .offer, .invite, nil:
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
