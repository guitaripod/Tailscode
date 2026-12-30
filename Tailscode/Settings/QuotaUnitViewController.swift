import CodingAgentKit
import TailscodeCore
import UIKit

/// What limits and costs are counted in. The list picks percent, money or a unit; a unit's name, its
/// symbol and how many a full week holds are fields under it, and the head of the page says what the
/// choice comes to right now in the numbers of the person's own week. Every change is kept, on every
/// device, as it is made.
@MainActor
final class QuotaUnitViewController: UIViewController, UICollectionViewDelegate {
    private enum Section: Int { case preview, choices, own, left }
    private enum Item: Hashable { case preview, choice(Int), name, symbol, week, left }

    private var form = QuotaUnitForm()
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    /// Whether the page was opened to make a unit up, so its fields are what it owes first.
    private var owesFields: Bool

    init(toMakeUnit: Bool = false) {
        owesFields = toMakeUnit
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard owesFields else { return }
        owesFields = false
        showFields()
    }

    /// Brings the fields of a unit of the person's own into view; they sit under a list as tall as a phone.
    private func showFields() {
        guard let path = dataSource.indexPath(for: .week) else { return }
        collectionView.scrollToItem(at: path, at: .centeredVertically, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = QuotaUnitSetting.title
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.largeTitleDisplayMode = .never
        build()
        apply(animated: false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(changedElsewhere), name: MoneySetting.didChange, object: nil)
        Task { [weak self] in
            await Self.askServers()
            self?.redraw([.preview])
        }
    }

    /// Has the servers say how far the week is, so the page opens on today's numbers.
    private static func askServers() async {
        guard ConnectionController.shared.isDemoMode else {
            _ = await LiveQuotaFetcher.fetch(deadline: 10)
            return
        }
        var reports: [(String, UsageQuota)] = []
        for machine in ConnectionController.shared.allMachines() {
            if let quota = try? await machine.backend.usageQuota() { reports.append((machine.profile.name, quota)) }
        }
        QuotaWorthStore.learn(reports)
    }

    private func build() {
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.footerMode = .supplementary
        collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.readableList(using: config))
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.keyboardDismissMode = .interactive
        collectionView.delegate = self
        view.addSubview(collectionView)
        let plain = UICollectionView.CellRegistration<SurfaceListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, item)
        }
        let preview = UICollectionView.CellRegistration<QuotaUnitPreviewCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.show(self.form.preview)
        }
        let field = UICollectionView.CellRegistration<QuotaUnitFieldCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, item)
        }
        let toggle = UICollectionView.CellRegistration<SettingsSwitchCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            var content = UIListContentConfiguration.cell()
            content.text = QuotaUnitSetting.leftTitle
            cell.contentConfiguration = content
            cell.show(title: QuotaUnitSetting.leftTitle, isOn: self.form.unit.showsLeft) { [weak self] isOn in
                self?.change { $0.showsLeft(isOn) }
            }
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.footer()
            let section = self?.dataSource.sectionIdentifier(for: path.section)
            content.text = section == .choices ? QuotaUnitSetting.explanation : nil
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { list, path, item in
            switch item {
            case .preview: list.dequeueConfiguredReusableCell(using: preview, for: path, item: item)
            case .choice: list.dequeueConfiguredReusableCell(using: plain, for: path, item: item)
            case .name, .symbol, .week: list.dequeueConfiguredReusableCell(using: field, for: path, item: item)
            case .left: list.dequeueConfiguredReusableCell(using: toggle, for: path, item: item)
            }
        }
        dataSource.supplementaryViewProvider = { list, _, path in
            list.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
    }

    private func configure(_ cell: SurfaceListCell, _ item: Item) {
        guard case .choice(let index) = item else { return }
        var content = UIListContentConfiguration.cell()
        content.text = form.options[index]
        cell.contentConfiguration = content
        let isChosen = index == form.selected
        cell.accessories = isChosen ? [.checkmark(options: .init(tintColor: Theme.Color.accent))] : []
        cell.accessibilityTraits = isChosen ? [.button, .selected] : [.button]
    }

    private func configure(_ cell: QuotaUnitFieldCell, _ item: Item) {
        switch item {
        case .name:
            cell.show(title: QuotaUnitSetting.nameTitle, text: form.unit.name) { [weak self] text in
                self?.change { $0.name(text) }
            }
        case .symbol:
            cell.show(title: QuotaUnitSetting.symbolTitle, text: form.unit.symbol, isSymbol: true) { [weak self] text in
                self?.change { $0.symbol(text) }
            }
        case .week:
            cell.show(title: QuotaUnitSetting.weekTitle, text: form.weekText, isNumber: true) { [weak self] text in
                guard let count = QuotaUnitForm.week(from: text) else { return }
                self?.change { $0.week(count) }
            }
        default: break
        }
    }

    /// Takes a change and keeps it. The field being typed in is left alone.
    private func change(_ edit: (inout QuotaUnitForm) -> Void) {
        edit(&form)
        form.keep()
        redraw([.preview] + form.options.indices.map(Item.choice))
    }

    private func apply(animated: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.preview, .choices])
        snapshot.appendItems([.preview], toSection: .preview)
        snapshot.appendItems(form.options.indices.map(Item.choice), toSection: .choices)
        if form.isOwn {
            snapshot.appendSections([.own])
            snapshot.appendItems([.name, .symbol, .week], toSection: .own)
        }
        if form.offersLeft {
            snapshot.appendSections([.left])
            snapshot.appendItems([.left], toSection: .left)
        }
        dataSource.apply(snapshot, animatingDifferences: animated)
        redraw(snapshot.itemIdentifiers)
    }

    private func redraw(_ items: [Item]) {
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems(items.filter { snapshot.indexOfItem($0) != nil })
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// Another device chose, or the servers learned what a week is worth.
    @objc private func changedElsewhere() {
        guard QuotaUnitSetting.chosen != form.unit.settled else { return redraw([.preview]) }
        guard !collectionView.visibleCells.contains(where: { ($0 as? QuotaUnitFieldCell)?.isTyping == true }) else { return }
        form = QuotaUnitForm()
        apply(animated: true)
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .choice, .name, .symbol, .week: true
        case .preview, .left, nil: false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        (collectionView.cellForItem(at: indexPath) as? QuotaUnitFieldCell)?.startTyping()
        guard case .choice(let index)? = dataSource.itemIdentifier(for: indexPath), index != form.selected else { return }
        Theme.Haptics.selection()
        view.endEditing(true)
        form.pick(index)
        form.keep()
        apply(animated: true)
        if index == form.options.count - 1 { showFields() }
    }
}

/// The person's week as the Usage page draws it, in the unit being made, with what a cost comes to
/// under it.
@MainActor
private final class QuotaUnitPreviewCell: SurfaceListCell {
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let amountLabel = UILabel()
    private let noteLabel = UILabel()
    private let bar = PaceBar()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.Ramp.font(.panelDetail)
        titleLabel.textColor = Theme.Color.secondaryLabel
        detailLabel.font = Theme.Ramp.font(.panelFootnote)
        detailLabel.textColor = Theme.Color.secondaryLabel
        detailLabel.textAlignment = .right
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        amountLabel.font = UIFontMetrics(forTextStyle: .title1).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 28, weight: .bold))
        amountLabel.textColor = Theme.Color.label
        amountLabel.adjustsFontSizeToFitWidth = true
        amountLabel.minimumScaleFactor = 0.5
        noteLabel.font = Theme.Ramp.font(.panelDetail)
        noteLabel.textColor = Theme.Color.secondaryLabel
        noteLabel.numberOfLines = 0
        for label in [titleLabel, detailLabel, amountLabel, noteLabel] { label.adjustsFontForContentSizeCategory = true }
        bar.speaks = false
        bar.heightAnchor.constraint(equalToConstant: PaceBar.height).isActive = true
        let head = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        head.spacing = Theme.Spacing.s
        head.alignment = .firstBaseline
        let stack = UIStackView(arrangedSubviews: [head, amountLabel, bar, noteLabel])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.s
        stack.setCustomSpacing(Theme.Spacing.m, after: bar)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m),
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
        ])
        isAccessibilityElement = true
        accessibilityTraits = [.staticText, .updatesFrequently]
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ preview: QuotaUnitPreview) {
        titleLabel.text = preview.title
        detailLabel.text = preview.detail
        amountLabel.text = preview.amount
        noteLabel.text = preview.note
        noteLabel.isHidden = preview.note == nil
        bar.configure(preview.row)
        accessibilityLabel = preview.accessibilityLabel
    }
}

/// A row with its name on the left and a field on the right.
@MainActor
private final class QuotaUnitFieldCell: SurfaceListCell, UITextFieldDelegate {
    private static let fieldSize = CGSize(width: 180, height: 44)
    private let field = SymbolField()
    private var onChange: ((String) -> Void)?

    var isTyping: Bool { field.isFirstResponder }

    override init(frame: CGRect) {
        super.init(frame: frame)
        field.font = Theme.Ramp.font(.cardBody)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = Theme.Color.label
        field.textAlignment = .right
        field.returnKeyType = .done
        field.clearButtonMode = .whileEditing
        field.autocorrectionType = .no
        field.delegate = self
        field.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                self.onChange?(self.field.text ?? "")
            }, for: .editingChanged)
        field.frame.size = Self.fieldSize
        accessories = [
            .customView(
                configuration: .init(
                    customView: field, placement: .trailing(), reservedLayoutWidth: .custom(Self.fieldSize.width),
                    maintainsFixedSize: true))
        ]
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func startTyping() { field.becomeFirstResponder() }

    func show(
        title: String, text: String, isNumber: Bool = false, isSymbol: Bool = false, onChange: @escaping (String) -> Void
    ) {
        var content = UIListContentConfiguration.cell()
        content.text = title
        contentConfiguration = content
        field.accessibilityLabel = title
        field.keyboardType = isNumber ? .decimalPad : .default
        field.opensEmoji = isSymbol
        if !field.isFirstResponder { field.text = text }
        self.onChange = onChange
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

/// A field that opens on the emoji keyboard where a symbol is wanted, with every other one a tap away.
@MainActor
private final class SymbolField: UITextField {
    var opensEmoji = false

    override var textInputContextIdentifier: String? { opensEmoji ? "quota-unit-symbol" : super.textInputContextIdentifier }

    override var textInputMode: UITextInputMode? {
        guard opensEmoji else { return super.textInputMode }
        return UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
    }
}
