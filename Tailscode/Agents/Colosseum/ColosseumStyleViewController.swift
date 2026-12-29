import TailscodeCore
import UIKit

/// Everything there is to choose about the Colosseum, as Core words it. A choice is kept the moment
/// it is made and the world behind the sheet follows it, and one made anywhere else shows here.
@MainActor
final class ColosseumStyleViewController: UIViewController {
    /// The sheet's parts, in order: Core's groups, with the raid's sound under the world it is heard in.
    private enum Part: Hashable, CaseIterable {
        case world, raidSound, screen, words, approvals

        var group: ColosseumSetting.Group? {
            switch self {
            case .world: return .world
            case .raidSound: return nil
            case .screen: return .screen
            case .words: return .words
            case .approvals: return .approvals
            }
        }

        var title: String? { group.map(\.title) ?? RaidSoundWords.title }
    }

    private enum Row: Hashable {
        case setting(ColosseumSetting), raidSound

        var setting: ColosseumSetting? {
            if case .setting(let setting) = self { return setting }
            return nil
        }
    }

    private var list: UICollectionView!
    private var rows: UICollectionViewDiffableDataSource<Part, Row>!
    private let isSheet: Bool

    /// - Parameter isSheet: over the Colosseum and closed by its own button, or a page of Settings that goes back.
    init(isSheet: Bool = false) {
        self.isSheet = isSheet
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func present(from presenter: UIViewController) {
        let navigation = UINavigationController(rootViewController: ColosseumStyleViewController(isSheet: true))
        navigation.overrideUserInterfaceStyle = .dark
        if presenter.traitCollection.userInterfaceIdiom == .phone {
            navigation.modalPresentationStyle = .pageSheet
            navigation.sheetPresentationController?.detents = [.medium(), .large()]
            navigation.sheetPresentationController?.prefersGrabberVisible = true
        } else {
            navigation.modalPresentationStyle = .formSheet
        }
        presenter.present(navigation, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = isSheet ? String(localized: "Style") : ColosseumRoom.board.title
        view.backgroundColor = Theme.Color.groupedBackground
        if isSheet {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        }
        explain(.colosseum)
        let layout = UICollectionViewCompositionalLayout.readableList { index in
            var list = UICollectionLayoutListConfiguration.themed(.insetGrouped)
            list.headerMode = Part.allCases[index].title == nil ? .none : .supplementary
            return list
        }
        list = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.backgroundColor = .clear
        list.allowsSelection = false
        view.addSubview(list)
        makeRows()
        NotificationCenter.default.addObserver(self, selector: #selector(styleChanged), name: ColosseumStyleStore.didChange, object: nil)
    }

    private func makeRows() {
        let row = UICollectionView.CellRegistration<SurfaceListCell, ColosseumSetting> { [weak self] cell, _, setting in self?.fill(cell, with: setting) }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { view, _, index in
            var content = UIListContentConfiguration.header()
            content.text = Part.allCases[index.section].title
            view.contentConfiguration = content
        }
        let sound = UICollectionView.CellRegistration<RaidSoundCell, Row> { _, _, _ in }
        rows = UICollectionViewDiffableDataSource(collectionView: list) { list, index, item in
            guard let setting = item.setting else { return list.dequeueConfiguredReusableCell(using: sound, for: index, item: item) }
            return list.dequeueConfiguredReusableCell(using: row, for: index, item: setting)
        }
        rows.supplementaryViewProvider = { list, _, index in list.dequeueConfiguredReusableSupplementary(using: header, for: index) }
        var snapshot = NSDiffableDataSourceSnapshot<Part, Row>()
        for part in Part.allCases {
            snapshot.appendSections([part])
            snapshot.appendItems(part.group?.settings.map(Row.setting) ?? [.raidSound], toSection: part)
        }
        rows.apply(snapshot, animatingDifferences: false)
    }

    private func fill(_ cell: SurfaceListCell, with setting: ColosseumSetting) {
        let style = ColosseumStyleStore.current
        var content = UIListContentConfiguration.subtitleCell()
        content.text = setting.title
        content.textProperties.color = Theme.Color.label
        content.secondaryText = setting.note
        content.secondaryTextProperties.color = Theme.Color.secondaryLabel
        content.secondaryTextProperties.font = Theme.Ramp.font(.panelFootnote)
        cell.contentConfiguration = content
        cell.accessibilityIdentifier = "colosseum.style." + setting.id
        cell.accessories = [setting.choices.isEmpty ? toggle(setting, in: style) : choices(setting, in: style)]
    }

    private func choices(_ setting: ColosseumSetting, in style: ColosseumStyle) -> UICellAccessory {
        let chosen = setting.chosen(in: style)
        var look = UIButton.Configuration.plain()
        look.title = setting.choices[chosen]
        look.indicator = .popup
        look.baseForegroundColor = Theme.Color.secondaryLabel
        look.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 0)
        look.titleLineBreakMode = .byTruncatingTail
        let button = UIButton(configuration: look)
        button.showsMenuAsPrimaryAction = true
        button.menu = UIMenu(
            options: .singleSelection,
            children: setting.choices.enumerated().map { index, name in
                UIAction(title: name, state: index == chosen ? .on : .off) { [weak self] _ in self?.choose(index, for: setting) }
            })
        button.accessibilityLabel = setting.title
        button.accessibilityValue = setting.choices[chosen]
        return .customView(configuration: UICellAccessory.CustomViewConfiguration(customView: button, placement: .trailing()))
    }

    private func toggle(_ setting: ColosseumSetting, in style: ColosseumStyle) -> UICellAccessory {
        let toggle = UISwitch()
        toggle.isOn = setting.chosen(in: style) == 1
        toggle.accessibilityLabel = setting.title
        toggle.addAction(UIAction { [weak self] action in self?.choose((action.sender as? UISwitch)?.isOn == true ? 1 : 0, for: setting) }, for: .valueChanged)
        return .customView(configuration: UICellAccessory.CustomViewConfiguration(customView: toggle, placement: .trailing()))
    }

    private func choose(_ index: Int, for setting: ColosseumSetting) {
        Theme.Haptics.selection()
        ColosseumStyleStore.save(setting.choosing(index, in: ColosseumStyleStore.current))
    }

    /// The rows say what stands now; the switch a finger is on already does.
    @objc private func styleChanged() {
        var snapshot = rows.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { $0.setting?.choices.isEmpty == false })
        rows.apply(snapshot, animatingDifferences: false)
    }
}
