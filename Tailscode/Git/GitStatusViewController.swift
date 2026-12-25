import AgentTestSupport
import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// Ink for a line whose runs mean different things — the chip, the working-tree summary. Each run
/// is drawn in the colour of the thing it counts, because a number a reader has to read a word to
/// interpret is a number they have already stopped glancing at.
enum GitInk {
    static func line(_ parts: [GitBadgePart], font: UIFont? = nil) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for part in parts {
            if text.length > 0 { text.append(NSAttributedString(string: " ")) }
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: part.tone.ink]
            if let font { attributes[.font] = font }
            text.append(NSAttributedString(string: part.text, attributes: attributes))
        }
        return text
    }
}

extension GitTone {
    /// The colour a run of this meaning is written in. Neutral stays label-coloured rather than
    /// borrowing a signal slot: a branch name is not a state.
    var ink: UIColor { self == .neutral ? Theme.Color.label : color }

    var color: UIColor {
        switch self {
        case .added: return Theme.Color.success
        case .removed: return Theme.Color.danger
        case .changed: return Theme.Color.info
        case .untracked: return Theme.Color.tertiaryLabel
        case .conflict: return Theme.Color.warning
        case .neutral: return Theme.Color.secondaryLabel
        }
    }
}

/// What the repository behind this conversation is doing — and nothing about doing anything to it.
///
/// The panel is read-only by design: the state a change lands in is the thing that is genuinely
/// hard to know from a transcript, while a commit made from a phone is a commit nobody reviewed on
/// the machine that has to live with it. So it answers the questions a person actually has mid-turn
/// — which branch, whose change each file is, how far the work has got and which chat did it, what
/// a change actually is — and offers no button that writes.
///
/// The history is not a list of commits. It is the layers git already draws lines between (not
/// pushed, on the upstream, in each tag), and inside each the chats whose commits are in it, each
/// opening to its commits. A press and hold on a commit or a file shows its change without leaving.
@MainActor
final class GitStatusViewController: UIViewController {
    /// Held on the page beside a conversation rather than presented over it, so there is nothing
    /// to be done with and no Done to press.
    var isBesideConversation = false

    /// The conversation the panel was opened from, so its own work reads as its own; the server it
    /// is on; who made each commit; and what opens another conversation.
    struct Context {
        let here: GitStrata.Here
        let place: String
        let makers: @Sendable () async -> [String: GitStrata.Maker]
        let openChat: @MainActor (GitStrata.Maker) -> Void
    }

    private enum Section: Hashable {
        case header
        case now
        case files(GitSection.Kind)
        case layer(GitStrata.Stratum)
        case note
    }

    private enum Item: Hashable {
        case header
        case fact(GitFact)
        case whose(GitStrata.Group)
        case change(GitRow)
        case run(GitStrata.Run)
        case commit(GitCommitRow)
        case patch(PatchLine)
        case patchFoot(GitRow)
        case note(String)
    }

    /// One line of a change opened in place, tied to its file so two files that share a blank
    /// context line never share an identity.
    private struct PatchLine: Hashable {
        let owner: GitRow
        let line: GitDiffLine
    }

    private static let inlineLineLimit = 200

    private let backend: any GitObservingBackend
    private let directory: String?
    private let sessionID: String?
    private let context: Context?
    private var state: GitState?
    private var strata: GitStrata?
    private var makers: [String: GitStrata.Maker] = [:]
    private var loadFailure: String?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private let spinner = ActivityBadgeView(pointSize: 16)
    private let refresher = UIRefreshControl()
    private var makersTask: Task<Void, Never>?
    private var isStaged = false
    private var patches: [GitRow: [GitDiffLine]] = [:]
    private var loadingPatches: Set<GitRow> = []

    init(
        backend: any GitObservingBackend, directory: String?, sessionID: String?,
        context: Context? = nil
    ) {
        self.backend = backend
        self.directory = directory
        self.sessionID = sessionID
        self.context = context
        super.init(nibName: nil, bundle: nil)
    }

    /// A panel drawn from a repository that is already in hand, for a fixture and a picture:
    /// nothing is asked of any server, and a change opens the fixture's own patch.
    convenience init(staged state: GitState, context: Context) {
        self.init(backend: MockBackend(), directory: nil, sessionID: nil, context: context)
        self.state = state
        self.isStaged = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit { makersTask?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        title = String(localized: "Repository")
        if !isBesideConversation {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                systemItem: .done,
                primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        }
        explain(.files)

        var configuration = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        configuration.headerMode = .supplementary
        configuration.backgroundColor = .clear
        configuration.itemSeparatorHandler = { [weak self] indexPath, separators in
            var separators = separators
            if case .patch? = self?.dataSource.itemIdentifier(for: indexPath) {
                separators.topSeparatorVisibility = .hidden
                separators.bottomSeparatorVisibility = .hidden
            }
            return separators
        }
        collectionView = UICollectionView(
            frame: .zero,
            collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.refreshControl = refresher
        refresher.addAction(UIAction { [weak self] _ in self?.load(showSpinner: false) }, for: .valueChanged)
        view.addSubview(collectionView)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        configureDataSource()
        makers = GitStrata.makers(in: ShippedDesk.shared.held)
        if state != nil {
            loadMakers()
            apply()
        } else {
            load(showSpinner: true)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("git", feature: true)
    }

    private func configureDataSource() {
        let header = UICollectionView.CellRegistration<GitHeaderCell, Item> {
            [weak self] cell, _, _ in
            guard let state = self?.state else { return }
            cell.apply(state)
            cell.accessories = state.facts.isEmpty
                ? []
                : [.outlineDisclosure(displayed: .always, options: .init(style: .header, tintColor: Theme.Color.tertiaryLabel))]
        }
        let fact = UICollectionView.CellRegistration<UICollectionViewListCell, GitFact> {
            cell, _, fact in
            var content = UIListContentConfiguration.valueCell()
            content.text = fact.label
            content.secondaryText = fact.value
            content.textProperties.font = Theme.Ramp.font(.panelDetail)
            content.textProperties.color = Theme.Color.tertiaryLabel
            content.secondaryTextProperties.font = Theme.Ramp.font(.panelDetail)
            content.secondaryTextProperties.color =
                fact.tone == .neutral ? Theme.Color.label : fact.tone.color
            content.secondaryTextProperties.lineBreakMode = .byTruncatingHead
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
            cell.accessibilityLabel = "\(fact.label), \(fact.value)"
        }
        let change = UICollectionView.CellRegistration<UICollectionViewListCell, GitRow> {
            [weak self] cell, _, row in
            var content = cell.defaultContentConfiguration()
            content.text = row.name
            var place = row.folder
            if let original = row.original { place = String(localized: "was \(original)") }
            if self?.strata?.knowsOwners == true, row.staged {
                place += (place.isEmpty ? "" : " · ") + Localized.text("staged")
            }
            content.secondaryText = place.isEmpty ? nil : place
            content.image = UIImage(
                systemName: row.kind.symbol,
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote))
            content.imageProperties.tintColor = row.tone.color
            content.textProperties.font = Theme.Ramp.font(.panelLabel)
            content.secondaryTextProperties.font = Theme.Ramp.font(.panelFootnote)
            content.secondaryTextProperties.color = Theme.Color.tertiaryLabel
            content.secondaryTextProperties.lineBreakMode = .byTruncatingHead
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
            cell.accessibilityLabel = row.spoken
            var accessories: [UICellAccessory] = []
            let open = self?.patches[row] != nil
            accessories.append(
                .customView(
                    configuration: .init(
                        customView: UIImageView(
                            image: UIImage(
                                systemName: open ? "chevron.down" : "chevron.right",
                                withConfiguration: UIImage.SymbolConfiguration(
                                    textStyle: .caption2, scale: .small)
                            )?.withTintColor(Theme.Color.tertiaryLabel, renderingMode: .alwaysOriginal)),
                        placement: .trailing(displayed: .always), reservedLayoutWidth: .actual)))
            if let counts = Self.counts(row) {
                let label = UILabel()
                label.attributedText = counts
                label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                accessories.append(
                    .customView(
                        configuration: .init(
                            customView: label, placement: .trailing(displayed: .always))))
            }
            cell.accessories = accessories
        }
        let whose = UICollectionView.CellRegistration<UICollectionViewListCell, GitStrata.Group> {
            cell, _, group in
            var content = cell.defaultContentConfiguration()
            content.text = group.title
            content.secondaryText = group.count
            content.prefersSideBySideTextAndSecondaryText = true
            content.textProperties.font = Theme.Ramp.font(.rowTitleStrong)
            content.secondaryTextProperties.font = Theme.Ramp.font(.panelFootnote)
            content.secondaryTextProperties.color = Theme.Color.tertiaryLabel
            content.image = UIImage(
                systemName: "circle.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .bold))
            content.imageProperties.tintColor = group.tone.color
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
            cell.accessories = group.opens == nil ? [] : [Self.opensAccessory()]
            cell.accessibilityLabel = group.title + ", " + group.count
            cell.accessibilityTraits = group.opens == nil ? .header : .button
        }
        let run = UICollectionView.CellRegistration<UICollectionViewListCell, GitStrata.Run> {
            cell, _, run in
            var content = cell.defaultContentConfiguration()
            let lone = run.maker == nil
            content.text = run.title
            content.secondaryText = lone
                ? run.trailing
                : [run.trailing, Self.commitCount(run.commits.count)].filter { !$0.isEmpty }
                    .joined(separator: " · ")
            content.textProperties.font = Theme.Ramp.font(lone ? .panelLabel : .rowTitleStrong)
            content.textProperties.numberOfLines = 2
            content.secondaryTextProperties.font = Theme.Ramp.font(.panelFootnote)
            content.secondaryTextProperties.color = Theme.Color.tertiaryLabel
            content.image = UIImage(
                systemName: lone ? "circle" : "diamond.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .semibold))
            content.imageProperties.tintColor = lone ? Theme.Color.tertiaryLabel : Theme.Color.special
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
            var accessories: [UICellAccessory] = []
            if !lone {
                accessories.append(
                    .outlineDisclosure(
                        displayed: .always,
                        options: .init(
                            style: run.isHere ? .header : .cell,
                            tintColor: Theme.Color.tertiaryLabel)))
            }
            if !lone, !run.isHere { accessories.insert(Self.opensAccessory(), at: 0) }
            cell.accessories = accessories
            cell.accessibilityLabel = run.spoken
        }
        let commit = UICollectionView.CellRegistration<UICollectionViewListCell, GitCommitRow> {
            cell, _, row in
            var content = cell.defaultContentConfiguration()
            content.text = GitStrata.line(row)
            content.textProperties.numberOfLines = 2
            content.textProperties.font = Theme.Ramp.font(.panelLabel)
            content.textProperties.color = Theme.Color.secondaryLabel
            content.secondaryText = row.age
            content.prefersSideBySideTextAndSecondaryText = true
            content.secondaryTextProperties.font = Theme.Ramp.font(.panelFootnote)
            content.secondaryTextProperties.color = Theme.Color.tertiaryLabel
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
            cell.accessories = []
            cell.accessibilityLabel = GitStrata.line(row) + ", " + row.age
        }
        let patch = UICollectionView.CellRegistration<GitDiffLineCell, PatchLine> {
            cell, _, item in
            cell.apply(item.line)
            cell.backgroundColor = Theme.Color.codeBackground
        }
        let foot = UICollectionView.CellRegistration<UICollectionViewListCell, GitRow> {
            cell, _, _ in
            var content = cell.defaultContentConfiguration()
            content.text = String(localized: "Open the full diff")
            content.textProperties.font = Theme.Ramp.font(.panelDetail)
            content.textProperties.color = Theme.Color.secondaryLabel
            cell.contentConfiguration = content
            var background = UIBackgroundConfiguration.listGroupedCell()
            background.backgroundColor = Theme.Color.codeBackground
            cell.backgroundConfiguration = background
            cell.accessories = [Self.opensAccessory()]
        }
        let note = UICollectionView.CellRegistration<UICollectionViewListCell, String> {
            cell, _, text in
            var content = cell.defaultContentConfiguration()
            content.text = text
            content.textProperties.font = Theme.Ramp.font(.panelDetail)
            content.textProperties.color = Theme.Color.secondaryLabel
            content.textProperties.numberOfLines = 0
            cell.contentConfiguration = content
            cell.backgroundConfiguration = Self.rowBackground()
        }

        dataSource = UICollectionViewDiffableDataSource<Section, Item>(
            collectionView: collectionView
        ) { view, indexPath, item in
            switch item {
            case .header:
                return view.dequeueConfiguredReusableCell(using: header, for: indexPath, item: item)
            case .fact(let row):
                return view.dequeueConfiguredReusableCell(using: fact, for: indexPath, item: row)
            case .whose(let group):
                return view.dequeueConfiguredReusableCell(using: whose, for: indexPath, item: group)
            case .change(let row):
                return view.dequeueConfiguredReusableCell(using: change, for: indexPath, item: row)
            case .run(let row):
                return view.dequeueConfiguredReusableCell(using: run, for: indexPath, item: row)
            case .commit(let row):
                return view.dequeueConfiguredReusableCell(using: commit, for: indexPath, item: row)
            case .patch(let line):
                return view.dequeueConfiguredReusableCell(using: patch, for: indexPath, item: line)
            case .patchFoot(let row):
                return view.dequeueConfiguredReusableCell(using: foot, for: indexPath, item: row)
            case .note(let text):
                return view.dequeueConfiguredReusableCell(using: note, for: indexPath, item: text)
            }
        }

        let sectionHeader = UICollectionView.SupplementaryRegistration<
            UICollectionViewListCell
        >(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] cell, _, indexPath in
            guard let self, let section = self.dataSource.sectionIdentifier(for: indexPath.section)
            else { return }
            var content = cell.defaultContentConfiguration()
            content.textProperties.font = Theme.Ramp.font(.rowTitleStrong)
            switch section {
            case .files(let kind):
                content.text = kind.title
                let rows = self.state?.sections.first { $0.kind == kind }?.rows.count ?? 0
                content.secondaryText = String(localized: "\(rows)")
                content.textProperties.color = kind.tone.color
            case .now:
                content.text = Localized.text("NOW")
                content.secondaryText = self.state.map { "+\(GitState.number($0.insertions)) −\(GitState.number($0.deletions))" }
            case .layer(let stratum):
                content.text = stratum.title.uppercased()
                content.textProperties.color = stratum.tone == .untracked ? Theme.Color.secondaryLabel : stratum.tone.color
                content.textProperties.font = Theme.Ramp.font(.sectionLabel)
            case .header, .note:
                content.text = nil
            }
            content.secondaryTextProperties.font = Theme.Ramp.font(.panelFootnote)
            content.secondaryTextProperties.color = Theme.Color.tertiaryLabel
            content.prefersSideBySideTextAndSecondaryText = true
            cell.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { view, kind, indexPath in
            view.dequeueConfiguredReusableSupplementary(using: sectionHeader, for: indexPath)
        }
    }

    private static func opensAccessory() -> UICellAccessory {
        .customView(
            configuration: .init(
                customView: UIImageView(
                    image: UIImage(
                        systemName: "arrow.up.forward",
                        withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption1, scale: .small)
                    )?.withTintColor(Theme.Color.tertiaryLabel, renderingMode: .alwaysOriginal)),
                placement: .trailing(displayed: .always), reservedLayoutWidth: .actual))
    }

    private static func commitCount(_ count: Int) -> String {
        count == 1 ? Localized.text("1 commit") : Localized.text("%d commits", count)
    }

    private static func rowBackground() -> UIBackgroundConfiguration {
        var background = UIBackgroundConfiguration.listGroupedCell()
        background.backgroundColor = Theme.Color.groupedSurface
        return background
    }

    /// Two numbers that mean opposite things, so they are never one colour. Nothing is drawn for a
    /// file with no lines to count — a `+0` is a number a reader has to stop and dismiss.
    private static func counts(_ row: GitRow) -> NSAttributedString? {
        guard row.hasCounts || !row.detail.isEmpty else { return nil }
        guard row.hasCounts else {
            return NSAttributedString(
                string: row.detail, attributes: [.foregroundColor: Theme.Color.tertiaryLabel])
        }
        let text = NSMutableAttributedString()
        if row.insertions > 0 {
            text.append(
                NSAttributedString(
                    string: "+\(GitState.number(row.insertions))",
                    attributes: [.foregroundColor: Theme.Color.success]))
        }
        if row.deletions > 0 {
            if text.length > 0 { text.append(NSAttributedString(string: " ")) }
            text.append(
                NSAttributedString(
                    string: "−\(GitState.number(row.deletions))",
                    attributes: [.foregroundColor: Theme.Color.danger]))
        }
        return text
    }

    private func load(showSpinner: Bool) {
        if showSpinner { spinner.working(true, spoken: String(localized: "Reading the repository")) }
        Task { [weak self] in
            guard let self else { return }
            do {
                let snapshot = try await self.backend.gitSnapshot(
                    directory: self.directory, sessionID: self.sessionID)
                self.state = snapshot.map { GitState(snapshot: $0) }
                self.loadFailure = snapshot == nil
                    ? String(localized: "This server does not report repository state.") : nil
            } catch {
                self.loadFailure = String(localized: "Could not read the repository.")
            }
            self.spinner.working(false)
            self.refresher.endRefreshing()
            self.apply()
            self.loadMakers()
        }
    }

    /// Asks every server who made the commits and draws the history again when the answer
    /// differs from what was held when the panel opened.
    private func loadMakers() {
        guard let context, makersTask == nil else { return }
        makersTask = Task { [weak self] in
            let found = await context.makers()
            guard let self, !Task.isCancelled else { return }
            self.makersTask = nil
            guard found != self.makers else { return }
            self.makers = found
            self.apply()
        }
    }

    private func apply() {
        let held = dataSource.snapshot()
        let wasOpen =
            held.sectionIdentifiers.contains(.header)
            && dataSource.snapshot(for: .header).contains(.header)
            && dataSource.snapshot(for: .header).isExpanded(.header)
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        guard let state else {
            if let loadFailure {
                snapshot.appendSections([.note])
                snapshot.appendItems([.note(loadFailure)], toSection: .note)
            }
            dataSource.apply(snapshot, animatingDifferences: false)
            return
        }
        let strata = GitStrata(
            state: state, makers: makers, here: context?.here, herePlace: context?.place ?? "")
        self.strata = strata
        snapshot.appendSections([.header])
        if strata.knowsOwners {
            snapshot.appendSections([.now])
        } else {
            for section in state.sections {
                snapshot.appendSections([.files(section.kind)])
                snapshot.appendItems(section.rows.map(Item.change), toSection: .files(section.kind))
            }
        }
        let notes = notes(state)
        if !notes.isEmpty {
            snapshot.appendSections([.note])
            snapshot.appendItems(notes.map(Item.note), toSection: .note)
        }
        for stratum in strata.strata { snapshot.appendSections([.layer(stratum)]) }
        let animate = held.numberOfItems > 0
        dataSource.apply(snapshot, animatingDifferences: false)

        var header = NSDiffableDataSourceSectionSnapshot<Item>()
        header.append([.header])
        header.append(state.facts.map(Item.fact), to: .header)
        if wasOpen { header.expand([.header]) }
        dataSource.apply(header, to: .header, animatingDifferences: false)

        if strata.knowsOwners {
            var now = NSDiffableDataSourceSectionSnapshot<Item>()
            for group in strata.now {
                now.append([.whose(group)])
                now.append(group.rows.map(Item.change))
            }
            dataSource.apply(now, to: .now, animatingDifferences: false)
        }
        for stratum in strata.strata {
            var layer = NSDiffableDataSourceSectionSnapshot<Item>()
            for run in stratum.runs {
                guard run.maker != nil else {
                    layer.append([.run(run)])
                    continue
                }
                layer.append([.run(run)])
                layer.append(run.commits.map(Item.commit), to: .run(run))
                if run.commits.count <= GitStrata.Run.shownAtRest { layer.expand([.run(run)]) }
            }
            dataSource.apply(layer, to: .layer(stratum), animatingDifferences: animate)
        }
        restorePatches()
    }

    private func sectionsHoldingChanges() -> [Section] {
        dataSource.snapshot().sectionIdentifiers.filter {
            switch $0 {
            case .now, .files: return true
            default: return false
            }
        }
    }

    /// Opens again, after a redraw, every change that was open: a refresh never closes what a
    /// reader was in the middle of.
    private func restorePatches() {
        guard !patches.isEmpty else { return }
        var kept: [GitRow: [GitDiffLine]] = [:]
        for section in sectionsHoldingChanges() {
            var held = dataSource.snapshot(for: section)
            var touched = false
            for (row, lines) in patches where held.contains(.change(row)) {
                Self.open(row, lines, in: &held)
                kept[row] = lines
                touched = true
            }
            if touched { dataSource.apply(held, to: section, animatingDifferences: false) }
        }
        patches = kept
    }

    private static func open(
        _ row: GitRow, _ lines: [GitDiffLine],
        in held: inout NSDiffableDataSourceSectionSnapshot<Item>
    ) {
        let parent = Item.change(row)
        held.delete(held.snapshot(of: parent, includingParent: false).items)
        let items = lines.map { Item.patch(PatchLine(owner: row, line: $0)) } + [.patchFoot(row)]
        held.append(items, to: parent)
        held.expand([parent])
    }

    private func toggle(_ row: GitRow, at indexPath: IndexPath) {
        guard let section = dataSource.sectionIdentifier(for: indexPath.section) else { return }
        Theme.Haptics.tap()
        if patches[row] != nil {
            patches[row] = nil
            var held = dataSource.snapshot(for: section)
            held.delete(held.snapshot(of: .change(row), includingParent: false).items)
            dataSource.apply(held, to: section, animatingDifferences: true)
            reconfigure(row)
            return
        }
        guard loadingPatches.insert(row).inserted else { return }
        Task { [weak self] in
            guard let self else { return }
            let patch = (try? await self.patchText(row)) ?? nil
            self.loadingPatches.remove(row)
            let lines = GitPatchReader.lines(patch ?? "", limit: Self.inlineLineLimit).filter {
                $0.kind != .meta
            }
            self.patches[row] = lines
            var held = self.dataSource.snapshot(for: section)
            guard held.contains(.change(row)) else { return }
            Self.open(row, lines, in: &held)
            await self.dataSource.apply(held, to: section, animatingDifferences: true)
            self.reconfigure(row)
        }
    }

    private func reconfigure(_ row: GitRow) {
        var snapshot = dataSource.snapshot()
        guard snapshot.itemIdentifiers.contains(.change(row)) else { return }
        snapshot.reconfigureItems([.change(row)])
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func patchText(_ row: GitRow) async throws -> String? {
        if isStaged { return GitStrataDemo.patch }
        return try await backend.gitPatch(
            directory: directory, sessionID: sessionID, path: row.path, staged: row.staged)?.patch
    }

    private func notes(_ state: GitState) -> [String] {
        var notes: [String] = []
        if state.truncated, state.hiddenCount > 0 {
            notes.append(String(localized: "\(state.hiddenCount) more changed paths are not listed."))
        }
        if state.isClean, state.isRepository {
            notes.append(String(localized: "Nothing has been touched since the last commit."))
        }
        if !state.isRepository {
            notes.append(String(localized: "This conversation is not working inside a git repository."))
        }
        return notes
    }

    private func diff(_ row: GitRow) -> GitDiffViewController {
        GitDiffViewController(
            title: row.name, subtitle: row.path,
            load: { [backend, directory, sessionID, isStaged] in
                if isStaged { return GitStrataDemo.patch }
                return try await backend.gitPatch(
                    directory: directory, sessionID: sessionID, path: row.path, staged: row.staged)?
                    .patch
            })
    }

    private func diff(_ row: GitCommitRow) -> GitDiffViewController {
        GitDiffViewController(
            title: row.subject, subtitle: "\(row.short) · \(row.author) · \(row.age)",
            load: { [backend, directory, sessionID, isStaged] in
                if isStaged { return GitStrataDemo.patch }
                return try await backend.gitCommit(
                    directory: directory, sessionID: sessionID, hash: row.hash)?.patch
            })
    }

    private func openDiff(_ row: GitRow) {
        Theme.Haptics.tap()
        navigationController?.pushViewController(diff(row), animated: true)
    }

    private func openCommit(_ row: GitCommitRow) {
        Theme.Haptics.tap()
        navigationController?.pushViewController(diff(row), animated: true)
    }

    private func openChat(_ maker: GitStrata.Maker) {
        guard let context else { return }
        Theme.Haptics.tap()
        if isBesideConversation || presentingViewController == nil {
            context.openChat(maker)
        } else {
            dismiss(animated: true) { context.openChat(maker) }
        }
    }

    /// The run a commit is in, for what a press and hold on the commit offers.
    private func run(holding commit: GitCommitRow) -> GitStrata.Run? {
        strata?.strata.lazy.flatMap(\.runs).first { $0.commits.contains(commit) }
    }
}

extension GitStatusViewController {
    enum FirstKind {
        case change
        case commit
    }

    /// Opens the first row of a kind without a tap, so a screenshot run can reach the diff and the
    /// commit the same way a finger does.
    func openFirst(_ kind: FirstKind) {
        switch kind {
        case .change:
            guard let row = state?.sections.first?.rows.first else { return }
            openDiff(row)
        case .commit:
            guard let row = state?.commits.first else { return }
            openCommit(row)
        }
    }
}

extension GitStatusViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .fact, .note, .patch, .none: return false
        case .whose(let group): return group.opens != nil
        default: return true
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .change(let row): toggle(row, at: indexPath)
        case .patchFoot(let row): openDiff(row)
        case .commit(let row): openCommit(row)
        case .whose(let group): if let maker = group.opens { openChat(maker) }
        case .run(let run):
            if let maker = run.maker, !run.isHere {
                openChat(maker)
            } else if run.maker == nil, let only = run.commits.first {
                openCommit(only)
            }
        default: break
        }
    }

    /// A press and hold shows a file's or a commit's change in place, and offers the chat that
    /// made a commit: the answer to "what is this" without leaving the panel.
    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, let item = dataSource.itemIdentifier(for: indexPath)
        else { return nil }
        switch item {
        case .change(let row):
            return UIContextMenuConfiguration.offering(
                identifier: nil, previewProvider: { [weak self] in self?.diff(row) }
            ) { _ in
                UIMenu(children: [
                    UIAction(title: Localized.text("Copy Path"), image: UIImage(systemName: "doc.on.doc")) { _ in
                        UIPasteboard.general.string = row.path
                    }
                ])
            }
        case .commit(let row):
            return commitMenu(row)
        case .run(let run):
            if run.maker == nil, let only = run.commits.first { return commitMenu(only) }
            guard let maker = run.maker, !run.isHere else { return nil }
            return UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) { [weak self] _ in
                UIMenu(children: [
                    UIAction(
                        title: Localized.text("Open “%@”", maker.title),
                        image: UIImage(systemName: "bubble.left.and.text.bubble.right")
                    ) { _ in self?.openChat(maker) }
                ])
            }
        default:
            return nil
        }
    }

    private func commitMenu(_ row: GitCommitRow) -> UIContextMenuConfiguration {
        let maker = run(holding: row)?.maker
        return UIContextMenuConfiguration.offering(
            identifier: nil, previewProvider: { [weak self] in self?.diff(row) }
        ) { [weak self] _ in
            var actions: [UIMenuElement] = [
                UIAction(title: Localized.text("Copy Hash"), image: UIImage(systemName: "number")) { _ in
                    UIPasteboard.general.string = row.hash
                }
            ]
            if let maker, self?.context?.here.sessionID != maker.sessionID {
                actions.insert(
                    UIAction(
                        title: ShippedWords.openChat,
                        image: UIImage(systemName: "bubble.left.and.text.bubble.right")
                    ) { _ in self?.openChat(maker) }, at: 0)
            }
            return UIMenu(children: actions)
        }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: any UIContextMenuInteractionCommitAnimating
    ) {
        guard let preview = animator.previewViewController else { return }
        animator.addCompletion { [weak self] in
            self?.navigationController?.pushViewController(preview, animated: true)
        }
    }
}

/// The header: the branch first because it is the answer to "where am I", then what it owes the
/// upstream with the working tree in the same line, then where it is read from; and, when the
/// repository has stopped mid-merge, a line that says so above all of it. The rest of what a
/// repository says about itself (its head, its stash, its remote, its folder) is one press away,
/// under the header, rather than a table every glance has to read past.
final class GitHeaderCell: UICollectionViewListCell {
    private let branch = UILabel()
    private let summary = UILabel()
    private let provenance = UILabel()
    private let alert = UILabel()
    private let alertBox = UIView()
    private let column = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        branch.font = Theme.Ramp.font(.metricLarge)
        branch.textColor = Theme.Color.label
        branch.adjustsFontSizeToFitWidth = true
        branch.minimumScaleFactor = 0.6
        branch.lineBreakMode = .byTruncatingMiddle
        summary.font = Theme.Ramp.font(.panelDetail)
        summary.numberOfLines = 0
        provenance.font = Theme.Ramp.font(.panelFootnote)
        provenance.textColor = Theme.Color.tertiaryLabel
        provenance.lineBreakMode = .byTruncatingMiddle
        alert.font = Theme.Ramp.font(.rowTitleStrong)
        alert.textColor = Theme.Color.warning
        alert.numberOfLines = 0
        alertBox.backgroundColor = Theme.Color.warning.withAlphaComponent(0.14)
        alertBox.layer.cornerRadius = Theme.Radius.control
        alertBox.layer.cornerCurve = .continuous
        alert.translatesAutoresizingMaskIntoConstraints = false
        alertBox.addSubview(alert)
        NSLayoutConstraint.activate([
            alert.topAnchor.constraint(equalTo: alertBox.topAnchor, constant: Theme.Spacing.s),
            alert.bottomAnchor.constraint(
                equalTo: alertBox.bottomAnchor, constant: -Theme.Spacing.s),
            alert.leadingAnchor.constraint(
                equalTo: alertBox.leadingAnchor, constant: Theme.Spacing.m),
            alert.trailingAnchor.constraint(
                equalTo: alertBox.trailingAnchor, constant: -Theme.Spacing.m),
        ])
        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        column.addArrangedSubview(branch)
        column.addArrangedSubview(summary)
        column.addArrangedSubview(provenance)
        column.addArrangedSubview(alertBox)
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            column.bottomAnchor.constraint(
                equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m),
            column.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func apply(_ state: GitState) {
        branch.text = state.title
        let line = NSMutableAttributedString(
            string: state.sync,
            attributes: [.foregroundColor: state.syncTone.color, .font: Theme.Ramp.font(.panelDetail)])
        line.append(
            NSAttributedString(
                string: "  ", attributes: [.font: Theme.Ramp.font(.panelDetail)]))
        line.append(GitInk.line(state.summaryParts, font: Theme.Ramp.font(.panelDetail)))
        summary.attributedText = line
        let from = GitStrata.provenance(state)
        provenance.text = from
        provenance.isHidden = from.isEmpty
        alert.text = state.alert
        alertBox.isHidden = state.alert == nil
        accessibilityLabel = [state.title, state.sync, state.summary, from].filter { !$0.isEmpty }
            .joined(separator: ", ")
        var background = UIBackgroundConfiguration.listGroupedCell()
        background.backgroundColor = Theme.Color.groupedSurface
        backgroundConfiguration = background
    }
}
