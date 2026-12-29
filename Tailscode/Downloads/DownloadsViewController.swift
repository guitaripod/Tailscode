import MidgarCore
import TailscodeCore
import UIKit

/// Every download: what is under way with how far it has come, and what came, with the way to it.
final class DownloadsViewController: UIViewController {
    /// What a notice asked for on the way in.
    enum Wish {
        case open(String)
        case share(String)
    }

    static var wish: Wish?
    private static weak var standing: DownloadsViewController?

    static var isInView: Bool {
        standing?.viewIfLoaded?.window != nil && standing?.presentedViewController == nil
    }

    private enum Section: Hashable { case going, over }

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, String>!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = Localized.text("Downloads")
        view.backgroundColor = Theme.Color.groupedBackground
        configureList()
        configureSource()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(changed), name: DownloadCenter.changed, object: nil)
        center.addObserver(self, selector: #selector(moved), name: DownloadCenter.moved, object: nil)
        apply(animated: false)
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        Self.standing = self
        apply(animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("downloads", feature: true)
        see()
        grant()
    }

    /// What is on screen is no longer news, here or on the Lock Screen.
    private func see() {
        guard Self.isInView, UIApplication.shared.applicationState == .active else { return }
        let center = DownloadCenter.shared
        DownloadNotices.lower(center.records.filter(\.phase.isOver).map(\.id))
        center.markSeen()
    }

    private func grant() {
        guard let wish = Self.wish, viewIfLoaded?.window != nil else { return }
        Self.wish = nil
        switch wish {
        case .open(let id): DownloadCenter.shared.record(id).map { DownloadDesk.open($0, from: self) }
        case .share(let id): DownloadCenter.shared.record(id).map { DownloadDesk.share($0, from: self) }
        }
    }

    @objc private func changed() {
        apply(animated: view.window != nil)
        see()
        grant()
    }

    @objc private func moved() {
        guard view.window != nil else { return }
        for case let cell as DownloadCell in collectionView.visibleCells { cell.refresh() }
    }

    private func configureList() {
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = .supplementary
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let id = self?.dataSource.itemIdentifier(for: indexPath), let record = DownloadCenter.shared.record(id)
            else { return nil }
            let remove = UIContextualAction(
                style: .destructive, title: record.phase.isOver ? Localized.text("Remove") : Localized.text("Cancel")
            ) { _, _, done in
                DownloadCenter.shared.remove(id)
                done(true)
            }
            return UISwipeActionsConfiguration(actions: [remove])
        }
        collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.readableList(using: config))
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        view.addSubview(collectionView)
    }

    private func configureSource() {
        let cell = UICollectionView.CellRegistration<DownloadCell, String> { cell, _, id in cell.show(id) }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.prominentInsetGroupedHeader()
            let section = self?.dataSource.sectionIdentifier(for: indexPath.section)
            content.text = section == .going ? Localized.text("In progress") : Localized.text("Finished")
            content.secondaryText =
                indexPath.section == 0
                ? Localized.text("%@ free", DownloadWords.size(DownloadCenter.freeSpace)) : nil
            content.secondaryTextProperties.font = Theme.Ramp.font(.panelFootnote)
            content.secondaryTextProperties.color = Theme.Color.secondaryLabel
            content.prefersSideBySideTextAndSecondaryText = true
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { list, indexPath, id in
            list.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { list, _, indexPath in
            list.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    private func apply(animated: Bool) {
        let records = DownloadCenter.shared.records
        let going = records.filter { $0.phase != .done }
        let over = records.filter { $0.phase == .done }.sorted { ($0.endedAt ?? $0.askedAt) > ($1.endedAt ?? $1.askedAt) }
        var snapshot = NSDiffableDataSourceSnapshot<Section, String>()
        if !going.isEmpty {
            snapshot.appendSections([.going])
            snapshot.appendItems(going.map(\.id), toSection: .going)
        }
        if !over.isEmpty {
            snapshot.appendSections([.over])
            snapshot.appendItems(over.map(\.id), toSection: .over)
        }
        let known = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter(known.contains))
        dataSource.apply(snapshot, animatingDifferences: animated)
        contentUnavailableConfiguration = records.isEmpty ? Self.empty : nil
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis.circle"), menu: UIMenu(children: actions(hasOver: records.contains(where: \.phase.isOver))))
        navigationItem.rightBarButtonItem?.accessibilityLabel = Localized.text("More")
    }

    private func actions(hasOver: Bool) -> [UIMenuElement] {
        [
            UIAction(title: Localized.text("Show in Files"), image: UIImage(systemName: "folder")) { _ in
                DownloadDesk.showInFiles()
            },
            UIAction(
                title: Localized.text("Clear finished"), image: UIImage(systemName: "xmark"),
                attributes: hasOver ? [] : .disabled
            ) { _ in DownloadCenter.shared.clearFinished() },
        ]
    }

    private static let empty: UIContentUnavailableConfiguration = {
        var config = UIContentUnavailableConfiguration.empty()
        config.image = UIImage(systemName: "arrow.down.circle")
        config.text = Localized.text("Nothing downloaded yet")
        config.secondaryText = Localized.text(
            "Press the arrow on a video in a chat, or on a file of a machine, and it is kept here on this device.")
        return config
    }()
}

extension DownloadsViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath), let record = DownloadCenter.shared.record(id) else {
            return
        }
        if record.phase == .done, DownloadCenter.shared.shelf.place(of: record) != nil {
            DownloadDesk.open(record, from: self)
        } else {
            (collectionView.cellForItem(at: indexPath) as? DownloadCell)?.press()
        }
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let id = indexPaths.first.flatMap(dataSource.itemIdentifier), let record = DownloadCenter.shared.record(id)
        else { return nil }
        return UIContextMenuConfiguration.offering(actionProvider: { _ in UIMenu(children: DownloadCell.menu(record)) })
    }
}

/// A download on a line: what it is, how it stands, its bar while it comes, and the one thing most likely
/// wanted next under the thumb.
final class DownloadCell: SurfaceListCell {
    private let badge = UIImageView()
    private let name = UILabel()
    private let line = UILabel()
    private let bar = UIProgressView(progressViewStyle: .default)
    private let control = UIButton(type: .system)
    private var id: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        badge.contentMode = .center
        badge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        badge.layer.cornerRadius = 9
        badge.layer.cornerCurve = .continuous
        name.font = Theme.Ramp.font(.rowTitle)
        name.textColor = Theme.Color.label
        name.lineBreakMode = .byTruncatingMiddle
        name.adjustsFontForContentSizeCategory = true
        line.font = Theme.Ramp.font(.panelFootnote)
        line.numberOfLines = 2
        line.adjustsFontForContentSizeCategory = true
        bar.trackTintColor = Theme.Color.tertiaryLabel.withAlphaComponent(0.25)
        control.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 22), forImageIn: .normal)
        let words = UIStackView(arrangedSubviews: [name, bar, line])
        words.axis = .vertical
        words.spacing = 5
        for view in [badge, words, control] {
            view.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(view)
        }
        let floor = words.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 11)
        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
            badge.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 38),
            badge.heightAnchor.constraint(equalToConstant: 38),
            words.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: Theme.Spacing.m),
            words.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            floor,
            words.trailingAnchor.constraint(equalTo: control.leadingAnchor, constant: -Theme.Spacing.s),
            control.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.s),
            control.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            control.widthAnchor.constraint(equalToConstant: 44),
            control.heightAnchor.constraint(equalToConstant: 44),
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 62),
            separatorLayoutGuide.leadingAnchor.constraint(equalTo: words.leadingAnchor),
        ])
        isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ id: String) {
        self.id = id
        guard let record = DownloadCenter.shared.record(id) else { return }
        name.text = record.name
        badge.image = UIImage(systemName: DownloadWords.symbol(record.kind))
        configureControl(record)
        refresh()
    }

    /// What moves while a download comes, without the row being made again.
    func refresh() {
        guard let id, let record = DownloadCenter.shared.record(id) else { return }
        let reading = DownloadCenter.shared.reading(record)
        let ink = Self.ink(record)
        badge.tintColor = ink
        badge.backgroundColor = ink.withAlphaComponent(0.14)
        bar.progressTintColor = ink
        bar.isHidden = record.phase.isOver
        bar.setProgress(Float(reading.fraction ?? 0), animated: false)
        var words = DownloadWords.lines(reading)
        if record.phase == .done, record.landing != .photos, DownloadCenter.shared.shelf.place(of: record) == nil {
            words = record.landing == .share
                ? Localized.text("The copy made for sharing has been cleared.")
                : Localized.text("The file is no longer on this device.")
        }
        if line.text != words { line.text = words }
        line.textColor = record.phase == .failed ? Theme.Color.danger : Theme.Color.secondaryLabel
        accessibilityLabel = record.name
        accessibilityValue = record.phase == .running ? DownloadWords.spoken(reading) : words
    }

    func press() {
        if control.menu != nil { control.performPrimaryAction() } else { control.sendActions(for: .primaryActionTriggered) }
    }

    private static func ink(_ record: DownloadRecord) -> UIColor {
        switch record.phase {
        case .asking, .running, .finishing: return Theme.Color.accent
        case .paused: return Theme.Color.secondaryLabel
        case .done: return Theme.Color.success
        case .failed: return Theme.Color.danger
        }
    }

    static func menu(_ record: DownloadRecord) -> [UIMenuElement] {
        guard record.phase == .done else { return DownloadDesk.steps(record) }
        return DownloadDesk.arrived(record) + [
            UIMenu(
                options: .displayInline,
                children: [
                    UIAction(title: Localized.text("Remove from the list"), image: UIImage(systemName: "xmark")) { _ in
                        DownloadCenter.shared.remove(record.id)
                    }
                ])
        ]
    }

    private func configureControl(_ record: DownloadRecord) {
        let center = DownloadCenter.shared
        control.removeTarget(nil, action: nil, for: .allEvents)
        control.menu = nil
        control.showsMenuAsPrimaryAction = false
        control.isHidden = false
        accessibilityTraits = .button
        switch record.phase {
        case .asking, .running: put("pause.circle.fill", Localized.text("Pause")) { center.pause(record.id) }
        case .paused: put("play.circle.fill", Localized.text("Resume")) { center.resume(record.id) }
        case .failed where record.failure == .photosRefused:
            control.setImage(UIImage(systemName: "ellipsis.circle.fill"), for: .normal)
            control.menu = UIMenu(children: DownloadDesk.steps(record))
            control.showsMenuAsPrimaryAction = true
        case .failed: put("arrow.clockwise.circle.fill", Localized.text("Try again")) { center.resume(record.id) }
        case .finishing: control.isHidden = true
        case .done:
            guard center.shelf.place(of: record) != nil else {
                control.isHidden = true
                accessibilityTraits = []
                return
            }
            put("square.and.arrow.up", Localized.text("Share")) { [weak self] in
                DownloadDesk.front.map { DownloadDesk.share(record, from: $0, source: self?.control) }
            }
        }
    }

    private func put(_ symbol: String, _ title: String, _ act: @escaping @MainActor () -> Void) {
        control.setImage(UIImage(systemName: symbol), for: .normal)
        control.addAction(
            UIAction(identifier: UIAction.Identifier("download")) { _ in
                Theme.Haptics.tap()
                act()
            }, for: .primaryActionTriggered)
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: title) { _ in
                act()
                return true
            }
        ]
    }
}
