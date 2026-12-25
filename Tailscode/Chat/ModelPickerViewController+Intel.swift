import TailscodeCore
import UIKit

extension ModelPickerViewController {
    /// The suggestion turned down, from its menu, its fold or its card.
    func skipSuggestion() {
        guard chooser.suggestion != nil else { return }
        chooser.skipSuggestion()
        Theme.Haptics.selection()
        applySnapshot(keepingScroll: true)
    }

    /// The suggestion, taken as a pick from the list would take it.
    func takeSuggestion() {
        guard let row = chooser.suggestion else { return }
        commit(row.pick)
    }

    /// The suggested model, found in the list and lit where it stands.
    func inspectSuggestion() {
        guard chooser.focusSuggestion() else { return }
        applySnapshot(keepingScroll: true)
        guard let focused = chooser.focused, let indexPath = dataSource.indexPath(for: focused.id) else { return }
        collectionView.selectItem(at: indexPath, animated: true, scrollPosition: .centeredVertically)
        Theme.Haptics.selection()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            self?.collectionView.deselectItem(at: indexPath, animated: true)
        }
    }

    /// The list moved onto a model the week's board names, with the cursor on its row.
    func reach(_ route: ModelRoute) {
        guard chooser.reveal(route) else { return }
        syncMachines()
        syncDoors()
        applySnapshot()
        scrollToFocused()
        Theme.Haptics.selection()
    }

    /// What taking a row does here, said as the press that does it.
    func takeWord(for row: ModelChooserRow) -> String {
        switch context {
        case .chat:
            return row.pick.isElsewhere ? String(localized: "Continue there") : String(localized: "Switch to it")
        case .composer: return String(localized: "Use it")
        case .serverDefault: return String(localized: "Make it the default")
        case .branch: return String(localized: "Ask it instead")
        case .party: return String(localized: "Put it in the slot")
        }
    }

    /// The widest list a column of its own still leaves the week room beside: an iPad held wide.
    static let railFrom: CGFloat = 960

    /// The week takes a column of its own once the screen has room for one, and gives it back
    /// when it narrows: Worth a look leaves the list for the column's card, and the bar's way onto
    /// the week steps aside while the board stands open beside it.
    func fitRail() {
        let wants = chooser.knowsTheWeek && traitCollection.horizontalSizeClass == .regular
            && view.bounds.width >= Self.railFrom
        if wants, rail == nil { makeRail() }
        guard let rail else { return }
        let width = view.bounds.width
        let column = wants ? ModelWeekRailView.width : 0
        collectionView.frame = CGRect(x: 0, y: 0, width: width - column, height: view.bounds.height)
        rail.frame = CGRect(x: width - column, y: 0, width: ModelWeekRailView.width, height: view.bounds.height)
        guard wants == rail.isHidden else { return }
        rail.isHidden = !wants
        weekItem?.isHidden = wants
        chooser.setLookInRail(wants)
        applySnapshot(keepingScroll: true)
        fitBand()
    }

    private func makeRail() {
        let board = ModelIntelBoardViewController(chooser: chooser, inColumn: true) { [weak self] route in
            self?.reach(route)
        }
        let asks = ModelWeekRailView.Asks(
            take: { [weak self] in self?.takeSuggestion() },
            skip: { [weak self] in self?.skipSuggestion() },
            inspect: { [weak self] in self?.inspectSuggestion() },
            takeWord: { [weak self] row in self?.takeWord(for: row) ?? "" })
        addChild(board)
        let made = ModelWeekRailView(board: board, asks: asks)
        made.isHidden = true
        view.addSubview(made)
        board.didMove(toParent: self)
        rail = made
    }

    /// Lets go of a week read from other catalogs; the next layout makes the column again.
    func dropRail() {
        guard let rail else { return }
        for board in children.compactMap({ $0 as? ModelIntelBoardViewController }) {
            board.willMove(toParent: nil)
            board.removeFromParent()
        }
        rail.removeFromSuperview()
        self.rail = nil
        weekItem?.isHidden = false
        view.setNeedsLayout()
    }

    func syncRail() {
        guard let rail, !rail.isHidden else { return }
        let row = chooser.suggestion
        rail.sync(suggestion: row, card: chooser.intelCard(for: row))
    }

    /// The week on OpenRouter, said for this fleet. A press on a model any machine runs comes back
    /// here with the list moved onto it, so the board is a way into the catalog, never around it.
    func openWeek(large: Bool = false, order: ModelIntelBoard.Order = .rising) {
        let board = ModelIntelBoardViewController(chooser: chooser, order: order) { [weak self] route in
            guard let self else { return }
            self.dismiss(animated: true) { self.reach(route) }
        }
        let navigation = UINavigationController(rootViewController: board)
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
            if large { sheet.selectedDetentIdentifier = .large }
        }
        present(navigation, animated: true)
    }
}

/// The week on OpenRouter as a short list: what this person can reach first, marked as theirs or
/// as reachable and named by the machine and door that run it, then what is elsewhere. Four
/// orders, each a question somebody discovering models asks: what is rising, what is new, what
/// everyone runs, what costs nothing.
@MainActor
final class ModelIntelBoardViewController: UITableViewController {
    private let chooser: ModelChooser
    private let onReach: (ModelRoute) -> Void
    private var order: ModelIntelBoard.Order
    private(set) var board: ModelIntelBoard
    private let picker = UISegmentedControl(items: ModelIntelBoard.Order.allCases.map(\.title))
    /// Whether the board stands in the picker's own column, which says where the figures come
    /// from in its heading and has nothing to close.
    private let inColumn: Bool

    var caption: String { board.caption }

    init(
        chooser: ModelChooser, inColumn: Bool = false, order: ModelIntelBoard.Order = .rising,
        onReach: @escaping (ModelRoute) -> Void
    ) {
        self.chooser = chooser
        self.onReach = onReach
        self.inColumn = inColumn
        self.order = order
        self.board = chooser.intelBoard(order: order)
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "This week")
        tableView.backgroundColor = Theme.Color.groupedBackground
        if inColumn { tableView.contentInsetAdjustmentBehavior = .never }
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        picker.selectedSegmentIndex = ModelIntelBoard.Order.allCases.firstIndex(of: order) ?? 0
        picker.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                self.order = ModelIntelBoard.Order.allCases[self.picker.selectedSegmentIndex]
                self.board = self.chooser.intelBoard(order: self.order)
                Theme.Haptics.selection()
                self.tableView.reloadData()
            }, for: .valueChanged)
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 52))
        picker.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(picker)
        NSLayoutConstraint.activate([
            picker.leadingAnchor.constraint(equalTo: header.layoutMarginsGuide.leadingAnchor),
            picker.trailingAnchor.constraint(equalTo: header.layoutMarginsGuide.trailingAnchor),
            picker.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        tableView.tableHeaderView = header
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "entry")
    }

    private var groups: [(title: String, entries: [ModelIntelBoard.Entry])] {
        [
            (String(localized: "On your machines"), board.reachable),
            (String(localized: "Elsewhere"), board.elsewhere),
        ].filter { !$0.entries.isEmpty }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { max(1, groups.count) }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        groups.isEmpty ? 0 : groups[section].entries.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        groups.isEmpty ? nil : groups[section].title
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        (!inColumn || board.captionStands) && section == max(0, groups.count - 1) ? board.caption : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let entry = groups[indexPath.section].entries[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "entry", for: indexPath)
        var content = UIListContentConfiguration.subtitleCell()
        content.text = entry.title
        content.textProperties.font = Theme.Ramp.font(.rowTitleStrong)
        content.textProperties.numberOfLines = 0
        content.secondaryText = entry.detail
        content.secondaryTextProperties.font = Theme.Ramp.font(.rowDetail)
        content.secondaryTextProperties.color =
            entry.relation == .elsewhere ? Theme.Color.tertiaryLabel : Theme.Color.secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        content.textToSecondaryTextVerticalPadding = 2
        if let mark = entry.mark {
            content.image = BrandMarkImage.image(mark, side: Self.markSide)
            content.imageProperties.tintColor = Theme.Color.brandMark(mark.mark)
        }
        content.imageProperties.reservedLayoutSize = CGSize(width: Self.markSide, height: Self.markSide)
        content.imageToTextPadding = Theme.Spacing.m
        cell.contentConfiguration = content
        let figure = UILabel()
        figure.text = entry.figure
        figure.font = UIFont.monospacedDigitSystemFont(
            ofSize: Theme.Ramp.font(.rowDetail).pointSize + 1, weight: .semibold)
        figure.textColor = entry.figureTone == .better ? Theme.Color.success : Theme.Color.secondaryLabel
        figure.sizeToFit()
        cell.accessoryView = figure
        cell.selectionStyle = entry.route == nil ? .none : .default
        cell.accessibilityLabel = [entry.title, entry.figure, entry.detail].joined(separator: ", ")
        cell.accessibilityTraits = entry.route == nil ? .staticText : .button
        return cell
    }

    private static let markSide: CGFloat = 20

    override func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        groups[indexPath.section].entries[indexPath.row].route == nil ? nil : indexPath
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let route = groups[indexPath.section].entries[indexPath.row].route else { return }
        onReach(route)
    }
}

/// The world's facts on a peek: each figure beside the same figure for a model the person uses,
/// as two short bars where a bar means something, so "smarter, dearer, same reach" reads at a
/// glance and the numbers are there for whoever wants them.
@MainActor
final class ModelIntelCardView: UIView {
    /// `plain` drops the card's own tint and the line of sources, for a card that stands inside
    /// another one which already says where its figures come from.
    init(card: ModelIntelCard, plain: Bool = false) {
        super.init(frame: .zero)
        var rows: [UIView] = []
        let heading = Self.label(
            card.against ?? String(localized: "From OpenRouter"), font: Theme.Ramp.font(.panelFootnote),
            color: Theme.Color.secondaryLabel)
        rows.append(heading)
        for line in card.lines { rows.append(Self.line(line)) }
        if !card.tags.isEmpty {
            let tags = Self.label(
                card.tags.joined(separator: " · "), font: Theme.Ramp.font(.panelFootnote),
                color: card.retires ? Theme.Color.warning : Theme.Color.secondaryLabel)
            rows.append(tags)
        }
        if !plain {
            rows.append(Self.label(card.source, font: Theme.Ramp.font(.rowDetail), color: Theme.Color.tertiaryLabel))
        }
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = 7
        stack.setCustomSpacing(9, after: heading)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = plain ? .zero : UIEdgeInsets(top: 11, left: 12, bottom: 11, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = plain ? .clear : Theme.Color.info.withAlphaComponent(0.08)
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        isAccessibilityElement = true
        accessibilityLabel = card.spoken
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func label(_ text: String, font: UIFont, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private static func color(_ tone: ModelIntelCard.Tone) -> UIColor {
        switch tone {
        case .better: return Theme.Color.success
        case .worse: return Theme.Color.warning
        case .same, .plain: return Theme.Color.label
        }
    }

    private static func line(_ line: ModelIntelCard.Line) -> UIView {
        let name = label(line.label, font: Theme.Ramp.font(.rowDetail), color: Theme.Color.tertiaryLabel)
        name.numberOfLines = 1
        name.setContentCompressionResistancePriority(.required, for: .horizontal)
        name.setContentHuggingPriority(.required, for: .horizontal)
        let value = NSMutableAttributedString(
            string: line.value,
            attributes: [
                .font: UIFont.monospacedDigitSystemFont(
                    ofSize: Theme.Ramp.font(.rowDetail).pointSize + 1, weight: .semibold),
                .foregroundColor: color(line.tone),
            ])
        if let baseline = line.baseline {
            value.append(
                NSAttributedString(
                    string: "  " + baseline,
                    attributes: [
                        .font: UIFont.monospacedDigitSystemFont(
                            ofSize: Theme.Ramp.font(.rowDetail).pointSize, weight: .regular),
                        .foregroundColor: Theme.Color.tertiaryLabel,
                    ]))
        }
        let figure = UILabel()
        figure.attributedText = value
        figure.textAlignment = .right
        figure.setContentCompressionResistancePriority(.required, for: .horizontal)
        figure.setContentHuggingPriority(.required, for: .horizontal)
        let bars = PairBars(value: line.bar, baseline: line.baselineBar, tone: color(line.tone))
        let row = UIStackView(arrangedSubviews: [name, bars, figure])
        row.spacing = 8
        row.alignment = .center
        name.widthAnchor.constraint(greaterThanOrEqualToConstant: 74).isActive = true
        return row
    }
}

/// Two thin bars, the model's over the one it is compared with. Empty where a bar means nothing,
/// which keeps the column the same width on every line.
private final class PairBars: UIView {
    private let top = UIView()
    private let under = UIView()
    private let value: Double?
    private let baseline: Double?

    init(value: Double?, baseline: Double?, tone: UIColor) {
        self.value = value
        self.baseline = baseline
        super.init(frame: .zero)
        top.backgroundColor = tone.withAlphaComponent(0.85)
        under.backgroundColor = Theme.Color.tertiaryLabel.withAlphaComponent(0.45)
        for bar in [top, under] {
            bar.layer.cornerRadius = 1.5
            addSubview(bar)
        }
        isAccessibilityElement = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        heightAnchor.constraint(equalToConstant: 10).isActive = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 10) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        top.isHidden = value == nil
        under.isHidden = baseline == nil
        top.frame = CGRect(x: 0, y: 1, width: width * CGFloat(value ?? 0), height: 3)
        under.frame = CGRect(x: 0, y: 6, width: width * CGFloat(baseline ?? 0), height: 3)
    }
}
