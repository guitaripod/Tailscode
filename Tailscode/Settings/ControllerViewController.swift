import TailscodeCore
import UIKit

/// The controller page: the pad that is connected as a live picture, how it is read, and what every button
/// does, each changed by pressing the button it is to have.
@MainActor
final class ControllerViewController: UIViewController, UICollectionViewDelegate {
    private enum Section: Hashable {
        case pad, ways, group(PadGroup), restore
    }

    private enum Item: Hashable {
        case picture, pad, uses, swaps, reach, rumbles, action(String), restore
    }

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private var map = PadMapFile.load()
    private var pad = PadHub.shared.pad
    private var ear: PadHub.Listening?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = PadWords.title
        explain(.keyboard)
        view.backgroundColor = Theme.Color.groupedBackground
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.delegate = self
        view.addSubview(collectionView)
        configureDataSource()
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        ear = PadHub.shared.listen { [weak self] event in
            switch event.kind {
            case .arrived, .left: DispatchQueue.main.async { self?.padChanged() }
            default: break
            }
        }
        padChanged()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        ear = nil
    }

    private func padChanged() {
        guard PadHub.shared.pad != pad else { return }
        pad = PadHub.shared.pad
        reload()
    }

    private func configureDataSource() {
        let picture = UICollectionView.CellRegistration<PadPictureCell, Item> { [weak self] cell, _, _ in cell.picture.show(self?.pad) }
        let plain = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in self?.dress(cell, item) }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.header()
            content.text = self?.dataSource.sectionIdentifier(for: path.section).flatMap(Self.heading)
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.footer()
            content.text = self?.dataSource.sectionIdentifier(for: path.section).flatMap { self?.footnote($0) }
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { view, path, item in
            item == .picture ? view.dequeueConfiguredReusableCell(using: picture, for: path, item: item)
                : view.dequeueConfiguredReusableCell(using: plain, for: path, item: item)
        }
        dataSource.supplementaryViewProvider = { view, kind, path in
            kind == UICollectionView.elementKindSectionHeader
                ? view.dequeueConfiguredReusableSupplementary(using: header, for: path)
                : view.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
    }

    private static func heading(_ section: Section) -> String? {
        if case .group(let group) = section { return group.title }
        return nil
    }

    private func footnote(_ section: Section) -> String? {
        switch section {
        case .pad: return pad == nil ? PadWords.noneDetail : PadWords.pressSomething
        case .ways: return pad.map(\.canRumble) == false ? PadWords.noRumble : nil
        case .restore: return PadWords.file
        case .group(let group): return group == PadGroup.allCases.first ? PadWords.buttonsDetail : nil
        }
    }

    private func reload() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.pad, .ways])
        snapshot.appendItems([.picture, .pad], toSection: .pad)
        let isOn = PadPreferences.current.isOn
        snapshot.appendItems(isOn ? [.uses, .swaps, .reach, .rumbles] : [.uses], toSection: .ways)
        if isOn {
            for section in PadMapEditor.sections() {
                snapshot.appendSections([.group(section.group)])
                snapshot.appendItems(section.definitions.map { .action($0.id) }, toSection: .group(section.group))
            }
            snapshot.appendSections([.restore])
            snapshot.appendItems([.restore], toSection: .restore)
        }
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func dress(_ cell: UICollectionViewListCell, _ item: Item) {
        var content = UIListContentConfiguration.subtitleCell()
        content.secondaryTextProperties.color = Theme.Color.secondaryLabel
        content.textToSecondaryTextVerticalPadding = 2
        cell.accessories = []
        let setting = PadPreferences.current
        switch item {
        case .picture: return
        case .pad:
            content.text = pad?.name ?? PadWords.none
            content.secondaryText = pad.map { pad in [PadWords.connected, pad.battery.map(PadWords.battery)].compactMap { $0 }.joined(separator: " · ") }
        case .uses:
            (content.text, content.secondaryText) = (PadWords.switchTitle, PadWords.switchDetail)
            cell.accessories = [toggle(setting.isOn) { $0.isOn = $1 }]
        case .swaps:
            (content.text, content.secondaryText) = (PadWords.swapsTitle, PadWords.swapsDetail)
            cell.accessories = [toggle(setting.swaps) { $0.swaps = $1 }]
        case .reach:
            (content.text, content.secondaryText) = (PadWords.reachTitle, PadWords.reachDetail)
            cell.accessories = [reaches(setting.reach)]
        case .rumbles:
            (content.text, content.secondaryText) = (PadWords.rumblesTitle, PadWords.rumblesDetail)
            cell.accessories = [toggle(setting.rumbles) { $0.rumbles = $1 }]
        case .action(let id):
            content.text = PadRegistry.definition(id)?.title
            let presses = Self.presses(of: id, in: map)
            cell.accessories = [Self.keys(presses, on: pad?.kind ?? .xbox)]
            cell.accessibilityValue = Self.spoken(presses, on: pad?.kind ?? .xbox)
        case .restore:
            content.text = PadWords.restoreAll
            content.textProperties.color = isCustomized ? Theme.Color.accent : Theme.Color.tertiaryLabel
        }
        cell.contentConfiguration = content
    }

    private var isCustomized: Bool { PadRegistry.all.contains { PadMapEditor.isCustomized($0.id, in: map) } }

    private func change(_ setting: (inout PadSetting) -> Void) {
        var now = PadPreferences.current
        let wasOn = now.isOn
        setting(&now)
        PadPreferences.current = now
        PadDriver.shared.adopt()
        Theme.Haptics.tap()
        if now.isOn != wasOn { reload() }
    }

    private func toggle(_ isOn: Bool, _ set: @escaping (inout PadSetting, Bool) -> Void) -> UICellAccessory {
        let control = UISwitch()
        control.isOn = isOn
        control.addAction(
            UIAction { [weak self, weak control] _ in
                guard let control else { return }
                self?.change { set(&$0, control.isOn) }
            }, for: .valueChanged)
        return .customView(configuration: .init(customView: control, placement: .trailing(), reservedLayoutWidth: .actual))
    }

    private func reaches(_ reach: PadReach) -> UICellAccessory {
        let control = UISegmentedControl(items: PadReach.allCases.map(\.title))
        control.selectedSegmentIndex = PadReach.allCases.firstIndex(of: reach) ?? 1
        control.addAction(
            UIAction { [weak self, weak control] _ in
                guard let control, PadReach.allCases.indices.contains(control.selectedSegmentIndex) else { return }
                self?.change { $0.reach = PadReach.allCases[control.selectedSegmentIndex] }
            }, for: .valueChanged)
        return .customView(configuration: .init(customView: control, placement: .trailing(), reservedLayoutWidth: .actual, maintainsFixedSize: true))
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .action: return true
        case .restore: return isCustomized
        default: return false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .action(let id): record(id, keeps: false)
        case .restore: write(Dictionary(uniqueKeysWithValues: PadRegistry.all.map { ($0.id, .restoreDefault) }))
        default: break
        }
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let path = indexPaths.first, case .action(let id)? = dataSource.itemIdentifier(for: path) else { return nil }
        return .offering { [weak self] _ in self?.menu(of: id) }
    }

    private func menu(of id: String) -> UIMenu {
        var items: [UIAction] = [
            UIAction(title: PadWords.change, image: UIImage(systemName: "gamecontroller")) { [weak self] _ in self?.record(id, keeps: false) },
            UIAction(title: PadWords.add, image: UIImage(systemName: "plus")) { [weak self] _ in self?.record(id, keeps: true) },
        ]
        if PadMapEditor.isCustomized(id, in: map) {
            items.append(UIAction(title: PadWords.restore, image: UIImage(systemName: "arrow.uturn.backward")) { [weak self] _ in self?.write([id: .restoreDefault]) })
        }
        if let changes = PadMapEditor.clearing(id, in: map) {
            items.append(UIAction(title: PadWords.clear, image: UIImage(systemName: "minus.circle"), attributes: .destructive) { [weak self] _ in self?.write(changes) })
        }
        return UIMenu(children: items)
    }

    private func record(_ id: String, keeps: Bool) {
        let recorder = PadRecordingViewController(PadRecording(for: id, keeps: keeps), in: map, on: pad?.kind ?? .xbox) { [weak self] changes in
            self?.write(changes)
        }
        present(recorder, animated: true)
    }

    private func write(_ changes: [String: PadMapFile.Change]) {
        do {
            try PadMapFile.write(changes)
        } catch {
            let alert = UIAlertController(title: PadWords.notSaved, message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
            present(alert, animated: true)
            return
        }
        map = PadMapFile.load()
        PadDriver.shared.adopt()
        reload()
    }

    private static func presses(of id: String, in map: PadMap) -> [PadPress] {
        var seen: Set<PadPress> = []
        return (map.specs[id] ?? []).compactMap { PadPress.parse($0)?.press }.filter { seen.insert($0).inserted }
    }

    private static func keys(_ presses: [PadPress], on kind: PadKind) -> UICellAccessory {
        let line = PadKeysView(presses, on: kind, none: PadWords.unbound)
        line.frame.size = line.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return .customView(configuration: .init(customView: line, placement: .trailing(), reservedLayoutWidth: .actual, maintainsFixedSize: true))
    }

    private static func spoken(_ presses: [PadPress], on kind: PadKind) -> String {
        guard !presses.isEmpty else { return PadWords.unbound }
        return presses.map { press in
            [press.isHeld ? PadWords.held : nil, press.with.map(kind.name(of:)), kind.name(of: press.button)].compactMap { $0 }.joined(separator: " ")
        }.joined(separator: ", ")
    }
}

/// The picture on a card of the list.
private final class PadPictureCell: UICollectionViewListCell {
    let picture = PadPictureView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(picture)
        let foot = picture.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m)
        foot.priority = .defaultHigh
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.l),
            picture.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.s),
            picture.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.s), foot,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
