import CodingAgentKit
import MidgarBoardUI
import MidgarUI
import TailscodeCore
import UIKit

/// Which chats the list column is showing, as the side of the window names it.
enum SidebarScope: Hashable {
    case all, live, saved, archived
    case server(String)
}

/// A place that fills the conversation column, or opens over the window, rather than choosing
/// what the list shows.
enum SidebarPlace: Hashable {
    case home, journal, usage, schedules, delegate, studio, masters, downloads
}

/// Everything the chat list knows that the side of the window shows beside it, taken from the one
/// listing the list already holds so the sidebar never asks a server a question of its own.
struct ChatListDigest: Equatable {
    struct Server: Equatable {
        let id: String
        let name: String
        let backend: AgentType
        let live: Int
        let unreachable: Bool
    }

    struct Pinned: Equatable {
        let key: String
        /// The machine the chat is on, which its key begins with.
        var profileID: String { key.firstIndex(of: "/").map { String(key[..<$0]) } ?? "" }
        let title: String
        let backend: AgentType
        let activity: ActivityKind?
        let unread: Bool
    }

    var servers: [Server] = []
    var live = 0
    var archived = 0
    var pinned: [Pinned] = []
}

/// What the sidebar draws: the listing's digest, and what the two columns beside it are holding.
struct SidebarReading: Equatable {
    var digest = ChatListDigest()
    var scope: SidebarScope?
    var place: SidebarPlace?
    var openChat: String?
    /// The master whose page is beside the list, by its row's id.
    var openMaster: String?
}

/// The side of the iPad's window. Two kinds of row live here and they are drawn differently on
/// purpose: a row that chooses what the list shows — every chat, the live ones, one server, the
/// saved or archived ones — holds the selection, and a place that opens beside the list — Home,
/// usage, a delegate board — is marked in the accent while it is the thing on screen. The two
/// facts are true at once, so they never share one highlight.
@MainActor
final class SidebarViewController: UIViewController {
    weak var owner: WorkspaceSplitViewController?

    private typealias Section = SidebarOutline.Section
    private typealias Item = SidebarOutline.Item

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private var reading = SidebarReading()
    private var wasRendering = false
    private var applied: SidebarReading?
    private let updateChip = UpdateChipButton()
    /// The Colosseum across the sidebar's top, edge to edge behind its title, which fights only while the sidebar is out.
    /// It is there to be looked at and leads nowhere.
    private let portal = ColosseumGlimpseView.portal()
    private let canopy = MidgarSidebarCanopyView()
    /// How far down the bar reached at its tallest in a sidebar of this size, with its large title out.
    private var tallestBar: (size: CGSize, reach: CGFloat) = (.zero, 0)
    /// The bug board's card, of glass, which stands over the list's foot in a copy that has a board. The list goes on
    /// behind it and rests above it at its end.
    private var boardFoot: UIView?
    /// Runs the list to the sidebar's edge while no card stands over its foot.
    private lazy var listToEdge = collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
    private static let collapsedKey = "tailscode.sidebar.collapsed"

    init() {
        super.init(nibName: nil, bundle: nil)
        portal.setHeld(true, by: .shut)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Tailscode"
        navigationItem.largeTitleDisplayMode = .always
        view.backgroundColor = .clear
        updateChip.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.tap()
                UpdateCenterViewController.present(from: self)
            }, for: .touchUpInside)
        configureCollectionView()
        configureDataSource()
        configureBars()
        observe()
        apply(force: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(false, animated: false)
        portal.wake(knowing: owner?.home.barWindow.glimpse.heard)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        portal.setHeld(true, by: .shut)
    }

    /// Takes a new reading of the columns and the listing. Rows are reconfigured only when what
    /// they draw changed, so a listing that ticks every few seconds costs the sidebar nothing.
    func render(_ next: SidebarReading) {
        reading = next
        apply()
    }

    private func observe() {
        let center = NotificationCenter.default
        for name: Notification.Name in [
            SavedChatStore.didChange, SessionPinStore.didChange, ImageStudio.didChange, ImageGenStore.didChange, ForgeStore.didChange,
        ] {
            center.addObserver(self, selector: #selector(storesDidChange), name: name, object: nil)
        }
        center.addObserver(
            self, selector: #selector(forgeDidChange), name: ForgeRunner.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(updatesDidChange), name: UpdateMonitor.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(storesDidChange), name: MasterDesk.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(storesDidChange), name: DownloadCenter.changed, object: nil)
    }

    @objc private func storesDidChange() { apply(force: true) }

    /// The sidebar says only whether a clip is rendering, and the board moves far more often than that.
    @objc private func forgeDidChange() {
        guard ForgeRunner.shared.isRendering != wasRendering else { return }
        wasRendering = ForgeRunner.shared.isRendering
        apply(force: true)
    }

    @objc private func updatesDidChange() { configureBars() }

    private func configureCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            var config = UICollectionLayoutListConfiguration(appearance: .sidebar)
            config.showsSeparators = false
            let section = self?.dataSource?.sectionIdentifier(for: index)
            config.headerMode = section == .places || section == nil ? .none : .firstItemInSection
            return NSCollectionLayoutSection.list(using: config, layoutEnvironment: environment)
        }
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.selectionFollowsFocus = true
        spreadCanopy()
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            listToEdge,
        ])
    }

    /// Lays the Colosseum behind the list and the title, which then is light on it in either appearance.
    private func spreadCanopy() {
        guard ColosseumGlimpseView.isAvailable else { return }
        canopy.frame = view.bounds
        canopy.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(canopy)
        canopy.liveView = portal
        navigationController?.navigationBar.overrideUserInterfaceStyle = .dark
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        placeCanopy()
    }

    /// Stands the Colosseum over the list where that has scrolled to, as tall as it is under the large title however
    /// small the title has become, and has the list begin under it.
    private func placeCanopy() {
        guard canopy.liveView != nil, view.bounds.width > 1 else { return }
        let bar = view.safeAreaInsets.top, drop = MidgarSidebarCanopyView.drop(in: view.bounds.size)
        if tallestBar.size != view.bounds.size { tallestBar = (view.bounds.size, 0) }
        tallestBar.reach = max(tallestBar.reach, bar)
        if abs(collectionView.contentInset.top - drop) > 0.5 {
            let rests = collectionView.contentOffset.y <= -collectionView.adjustedContentInset.top + 0.5
            collectionView.contentInset.top = drop
            if rests { collectionView.contentOffset.y = -collectionView.adjustedContentInset.top }
        }
        canopy.place(.init(height: tallestBar.reach + drop, listTop: -collectionView.contentOffset.y, bar: bar))
    }

    private func configureDataSource() {
        let header = UICollectionView.CellRegistration<UICollectionViewListCell, Section> {
            cell, _, section in
            var content = UIListContentConfiguration.header()
            content.text = SidebarOutline.title(of: section)
            cell.contentConfiguration = content
            cell.accessories = [.outlineDisclosure(options: .init(style: .header))]
        }
        let row = UICollectionView.CellRegistration<UICollectionViewListCell, Item> {
            [weak self] cell, _, item in
            self?.configure(cell, for: item)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            [weak self] collectionView, indexPath, item in
            if case .header(let section) = item {
                return collectionView.dequeueConfiguredReusableCell(
                    using: header, for: indexPath, item: section)
            }
            return collectionView.dequeueConfiguredReusableCell(
                using: row, for: indexPath, item: item)
        }
        dataSource.sectionSnapshotHandlers.willExpandItem = { item in
            guard case .header(let section) = item else { return }
            Self.setCollapsed(section, false)
        }
        dataSource.sectionSnapshotHandlers.willCollapseItem = { item in
            guard case .header(let section) = item else { return }
            Self.setCollapsed(section, true)
        }
    }

    /// The search field lives on the chat list, so the magnifier here brings the list out and
    /// puts the keyboard in it. New Chat and Settings sit at the foot, where a floating sidebar
    /// keeps its controls; the update mark joins them only while there is something to say.
    private func configureBars() {
        let search = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"),
            primaryAction: UIAction { [weak self] _ in self?.owner?.beginSearch() })
        search.accessibilityLabel = String(localized: "Search chats")
        navigationItem.rightBarButtonItem = search

        let newChat = UIBarButtonItem(
            title: String(localized: "New Chat"), image: nil,
            primaryAction: UIAction { [weak self] _ in self?.owner?.startNewChat() }, menu: nil)
        newChat.accessibilityLabel = String(localized: "New chat")
        if #available(iOS 26, *) {
            newChat.style = .prominent
        } else {
            newChat.style = .done
        }
        let settings = UIBarButtonItem(
            image: UIImage(systemName: "gearshape"),
            primaryAction: UIAction { [weak self] _ in self?.owner?.openSettings() })
        settings.accessibilityLabel = String(localized: "Settings")
        var items: [UIBarButtonItem] = [newChat, .flexibleSpace()]
        if let chip = UpdateLedger.rollup().chip {
            updateChip.apply(chip)
            let item = UIBarButtonItem(customView: updateChip)
            if #available(iOS 26, *) { item.hidesSharedBackground = true }
            items.append(item)
        }
        items.append(settings)
        toolbarItems = items
    }

    private func apply(force: Bool = false) {
        guard let dataSource else { return }
        guard force || applied != reading else { return }
        let animated = applied != nil
        applied = reading
        let outline = SidebarOutline.sections(reading)
        standBoard(outline.contains { $0.0 == .board })
        let structure = outline.filter { $0.0 != .board }
        if dataSource.snapshot().sectionIdentifiers != structure.map(\.0) {
            var sections = NSDiffableDataSourceSnapshot<Section, Item>()
            sections.appendSections(structure.map(\.0))
            dataSource.apply(sections, animatingDifferences: false)
        }
        for (section, items) in structure {
            var wanted = NSDiffableDataSourceSectionSnapshot<Item>()
            if section == .places {
                wanted.append(items)
            } else {
                let header = Item.header(section)
                wanted.append([header])
                wanted.append(items, to: header)
                if Self.isCollapsed(section) {
                    wanted.collapse([header])
                } else {
                    wanted.expand([header])
                }
            }
            let current = dataSource.snapshot(for: section)
            guard current.items != wanted.items || current.visibleItems != wanted.visibleItems
            else { continue }
            dataSource.apply(wanted, to: section, animatingDifferences: animated)
        }
        var snapshot = dataSource.snapshot()
        let rows = snapshot.itemIdentifiers.filter {
            if case .header = $0 { return false }
            return true
        }
        snapshot.reconfigureItems(rows)
        dataSource.apply(snapshot, animatingDifferences: false)
        syncSelection()
    }

    private func standBoard(_ stands: Bool) {
        guard stands != (boardFoot != nil) else { return }
        boardFoot?.removeFromSuperview()
        boardFoot = nil
        collectionView.contentInset.bottom = 0
        listToEdge.isActive = !stands
        guard stands else { return }
        let foot = MidgarBugBoard.sidebarFoot(over: collectionView)
        foot.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(foot)
        let area = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            foot.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            foot.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            foot.bottomAnchor.constraint(equalTo: area.bottomAnchor),
        ])
        boardFoot = foot
    }

    /// Every row listed and the card after them, in order and with folded sections' rows too, by the outline's ids: what
    /// the phone's drawer is held to.
    var listedIDs: [String] {
        guard let dataSource else { return [] }
        let rows: [String] = dataSource.snapshot().sectionIdentifiers.flatMap { dataSource.snapshot(for: $0).items }.compactMap { item in
            if case .header = item { return nil }
            return SidebarOutline.id(item)
        }
        return boardFoot == nil ? rows : rows + [SidebarOutline.id(.board)]
    }

    /// The selection is the list's scope and nothing else. It is set from the reading, not kept,
    /// so a scope chosen anywhere else — a Home card, the keyboard, the phone's stack before the
    /// window widened — is the one this side of the window shows.
    private func syncSelection() {
        let wanted = reading.scope.flatMap { dataSource.indexPath(for: .scope($0)) }
        for indexPath in collectionView.indexPathsForSelectedItems ?? [] where indexPath != wanted {
            collectionView.deselectItem(at: indexPath, animated: false)
        }
        if let wanted, collectionView.indexPathsForSelectedItems?.contains(wanted) != true {
            collectionView.selectItem(at: wanted, animated: false, scrollPosition: [])
        }
    }

    private func configure(_ cell: UICollectionViewListCell, for item: Item) {
        var content = UIListContentConfiguration.cell()
        var accessories: [UICellAccessory] = []
        content.textProperties.numberOfLines = 1
        content.textProperties.font = Theme.Ramp.font(.rowTitle)
        switch item {
        case .header, .board:
            return
        case .place(let place):
            content.text = SidebarOutline.title(of: place)
            content.image = UIImage(systemName: SidebarOutline.symbol(of: place))
            content.imageProperties.tintColor = SidebarOutline.tint(of: place)
            if reading.place == place {
                content.textProperties.font = Theme.Ramp.font(.rowTitleStrong)
                content.textProperties.color = Theme.Color.accent
                content.imageProperties.tintColor = Theme.Color.accent
            }
            if isBusy(place) { accessories.append(.working(spoken: Self.busyWords(of: place))) }
        case .scope(let scope):
            content.text = SidebarOutline.title(of: scope, in: reading.digest)
            content.image = image(of: scope)
            accessories += scopeAccessories(scope)
        case .master(let id):
            guard let row = MasterDesk.shared.board.rows.first(where: { $0.id == id }) else { break }
            content.text = row.master.name
            content.image = MasterStyle.mark(row, side: 22, traits: traitCollection)
            if reading.openMaster == id {
                content.textProperties.font = Theme.Ramp.font(.rowTitleStrong)
                content.textProperties.color = Theme.Color.accent
            }
            if row.master.task != nil {
                accessories.append(.working(spoken: MasterReading.state(row.master).text))
            } else if let count = MasterReading.badge(row.master) {
                accessories.append(Self.count(count))
            } else if !row.master.failingGuards.isEmpty {
                let warning = UIImageView(
                    image: UIImage(
                        systemName: "exclamationmark.triangle.fill",
                        withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
                warning.tintColor = Theme.Color.warning
                warning.accessibilityLabel = MasterReading.state(row.master).text
                accessories.append(
                    .customView(
                        configuration: .init(
                            customView: warning, placement: .trailing(displayed: .always), maintainsFixedSize: true)))
            }
            cell.accessibilityLabel = "\(row.master.name), \(MasterReading.state(row.master).text)"
        case .newMaster:
            content.text = MasterWords.newMaster
            content.image = UIImage(systemName: "plus")
            content.textProperties.color = Theme.Color.accent
            content.imageProperties.tintColor = Theme.Color.accent
        case .pinned(let key):
            guard let pinned = reading.digest.pinned.first(where: { $0.key == key }) else { break }
            content.text = SessionListViewController.displayTitle(pinned.title)
            content.image = UIImage(systemName: MachineMark.symbol(profileID: pinned.profileID, backend: pinned.backend))?
                .withTintColor(MachineMark.color(profileID: pinned.profileID, backend: pinned.backend), renderingMode: .alwaysOriginal)
            if pinned.unread { content.textProperties.font = Theme.Ramp.font(.rowTitleStrong) }
            if reading.openChat == key {
                content.textProperties.font = Theme.Ramp.font(.rowTitleStrong)
                content.textProperties.color = Theme.Color.accent
            }
            if let activity = pinned.activity {
                let badge = ActivityBadgeView(pointSize: 11)
                badge.activity = activity
                accessories.append(
                    .customView(
                        configuration: .init(
                            customView: badge, placement: .trailing(displayed: .always),
                            maintainsFixedSize: true)))
            }
        }
        content.imageProperties.maximumSize = CGSize(width: 22, height: 22)
        content.imageProperties.reservedLayoutSize = CGSize(width: 24, height: 22)
        cell.contentConfiguration = content
        cell.accessories = accessories
        cell.answersPointer(cornerRadius: Theme.Radius.control)
    }

    private func scopeAccessories(_ scope: SidebarScope) -> [UICellAccessory] {
        switch scope {
        case .live:
            return reading.digest.live > 0 ? Self.liveCount(reading.digest.live) : []
        case .saved:
            let saved = SavedChatStore.all().count
            return saved > 0 ? [Self.count(saved)] : []
        case .server(let id):
            guard let server = reading.digest.servers.first(where: { $0.id == id }) else { return [] }
            if server.unreachable {
                let mark = UIImageView(image: UIImage(systemName: "wifi.slash"))
                mark.tintColor = Theme.Color.tertiaryLabel
                mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
                mark.accessibilityLabel = String(localized: "Server unreachable")
                mark.isAccessibilityElement = true
                return [
                    .customView(
                        configuration: .init(
                            customView: mark, placement: .trailing(displayed: .always)))
                ]
            }
            return server.live > 0 ? Self.liveCount(server.live) : []
        case .all, .archived:
            return []
        }
    }

    private static func liveCount(_ count: Int) -> [UICellAccessory] {
        let badge = ActivityBadgeView(pointSize: 10)
        badge.activity = .working
        return [
            .customView(
                configuration: .init(
                    customView: badge, placement: .trailing(displayed: .always),
                    maintainsFixedSize: true)),
            .label(
                text: "\(count)", displayed: .always,
                options: .init(tintColor: Theme.Color.success, font: Theme.Ramp.font(.rowMeta))),
        ]
    }

    private static func count(_ count: Int) -> UICellAccessory {
        .label(
            text: "\(count)", displayed: .always,
            options: .init(tintColor: Theme.Color.tertiaryLabel, font: Theme.Ramp.font(.rowMeta)))
    }

    private func image(of scope: SidebarScope) -> UIImage? {
        UIImage(systemName: SidebarOutline.symbol(of: scope, in: reading.digest))?
            .withTintColor(SidebarOutline.tint(of: scope, in: reading.digest), renderingMode: .alwaysOriginal)
    }

    /// Whether the place has work going on now: a render, a picture or a download.
    private func isBusy(_ place: SidebarPlace) -> Bool {
        switch place {
        case .studio: return ForgeRunner.shared.isRendering || StudioNotices.shared.out > 0
        case .downloads: return DownloadCenter.shared.isBusy
        default: return false
        }
    }

    private static func busyWords(of place: SidebarPlace) -> String {
        switch place {
        case .downloads: return Localized.text("Downloading")
        default:
            return ForgeRunner.shared.isRendering
                ? String(localized: "A video is rendering") : String(localized: "A picture is being made")
        }
    }

    private static func isCollapsed(_ section: Section) -> Bool {
        (UserDefaults.standard.stringArray(forKey: collapsedKey) ?? []).contains("\(section)")
    }

    private static func setCollapsed(_ section: Section, _ collapsed: Bool) {
        var names = Set(UserDefaults.standard.stringArray(forKey: collapsedKey) ?? [])
        if collapsed { names.insert("\(section)") } else { names.remove("\(section)") }
        UserDefaults.standard.set(Array(names).sorted(), forKey: collapsedKey)
    }

    private func perform(_ place: SidebarPlace, from indexPath: IndexPath) {
        guard let workspace = owner else { return }
        Theme.Haptics.selection()
        switch place {
        case .home: workspace.showHome()
        case .journal: workspace.show(place: JournalViewController())
        case .usage: workspace.show(place: UsageViewController())
        case .schedules: workspace.show(place: SchedulesViewController())
        case .masters: workspace.show(place: MastersViewController())
        case .studio: workspace.home.presentStudio()
        case .downloads: workspace.show(place: DownloadsViewController())
        case .delegate: return openDelegate(from: indexPath)
        }
        workspace.sidebarDidChoose()
    }

    /// The delegate board of the machine chosen, asked from the row that asked.
    private func openDelegate(from indexPath: IndexPath) {
        guard let workspace = owner else { return }
        let cell = collectionView.cellForItem(at: indexPath)
        let middle = CGRect(origin: CGPoint(x: collectionView.bounds.midX, y: collectionView.bounds.midY), size: .zero)
        SidebarOutline.openDelegate(from: self, anchor: cell ?? collectionView, rect: cell?.bounds ?? middle) {
            [weak workspace] profile in
            guard let workspace else { return }
            workspace.showHome(animated: false)
            DelegateGate.open(from: workspace.home, profile: profile)
            workspace.sidebarDidChoose()
        }
    }

    private func choose(_ scope: SidebarScope) {
        guard let workspace = owner else { return }
        switch scope {
        case .all: workspace.showChats(.all)
        case .live: workspace.showChats(.all, filter: .live)
        case .server(let id): workspace.showChats(.machine(profileID: id))
        case .saved: workspace.showSaved()
        case .archived: workspace.showArchived()
        }
    }
}

extension SidebarViewController: UICollectionViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) { placeCanopy() }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath)
        -> Bool
    {
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return false }
        switch item {
        case .scope, .header:
            return true
        case .place(let place):
            perform(place, from: indexPath)
            return false
        case .pinned(let key):
            Theme.Haptics.selection()
            owner?.chatList.open(key: key)
            owner?.sidebarDidChoose()
            return false
        case .master(let id):
            guard let workspace = owner, let row = MasterDesk.shared.board.rows.first(where: { $0.id == id })
            else { return false }
            Theme.Haptics.selection()
            workspace.show(place: MasterViewController(row: row))
            workspace.sidebarDidChoose()
            return false
        case .newMaster:
            guard let cell = collectionView.cellForItem(at: indexPath) else { return false }
            MasterRouter.newMaster(from: self, sourceView: cell)
            return false
        case .board:
            MidgarBugBoard.open(from: self)
            return false
        }
    }

    /// A header row expands and collapses itself — its disclosure is the header style, which
    /// takes the whole row — so selecting one only has to give the selection back to the scope.
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case .scope(let scope) = dataSource.itemIdentifier(for: indexPath) else {
            collectionView.deselectItem(at: indexPath, animated: false)
            syncSelection()
            return
        }
        guard scope != reading.scope else {
            owner?.sidebarDidChoose()
            return
        }
        Theme.Haptics.selection()
        choose(scope)
        owner?.sidebarDidChoose()
    }

    func collectionView(
        _ collectionView: UICollectionView, selectionFollowsFocusForItemAt indexPath: IndexPath
    ) -> Bool {
        guard case .scope = dataSource.itemIdentifier(for: indexPath) else { return false }
        return true
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first,
            case .scope(.server(let id)) = dataSource.itemIdentifier(for: indexPath),
            let profile = ConnectionController.shared.machines.first(where: { $0.id == id })
        else { return nil }
        PadPresser.putKeyboardAway(in: view.window)
        return UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) {
            [weak self] _ in
            UIMenu(children: [
                UIAction(
                    title: String(localized: "New chat here"),
                    image: UIImage(systemName: "square.and.pencil")
                ) { _ in
                    guard let workspace = self?.owner else { return }
                    workspace.showHome()
                    workspace.home.aimCompose(at: profile.id)
                },
                UIAction(
                    title: DelegateEntryPoint.menuTitle,
                    image: UIImage(systemName: DelegateEntryPoint.symbol)
                ) { _ in
                    guard let workspace = self?.owner else { return }
                    workspace.showHome(animated: false)
                    DelegateGate.open(from: workspace.home, profile: profile)
                },
            ])
        }
    }
}
