import CodingAgentKit
import TailscodeCore
import UIKit

/// Every model the server offers, from every provider, as one list.
///
/// A catalog is not a menu. Two hundred rows, each repeating the same provider key under a name,
/// is a thing to scroll past rather than choose from — so the sections are model families, the
/// provider is a fact on the row beside the id, and the same model reached through two gateways is
/// one row that says so and opens onto both. None of that is decided here: `ModelChooser` in the
/// Kit folds, ranks and walks the catalog, and this draws its answer.
@MainActor
final class ModelPickerViewController: UIViewController {
    /// What this opening is for. A sheet kept between openings is handed the next one's.
    private(set) var order: ModelPickerOrder
    var chooser: ModelChooser
    /// What the list on show was made from, and when.
    private(set) var worn: ModelChooserAsk
    private var wornAt = Date()
    /// Whether the sheet has been on screen since it was laid out for its order: a person may have
    /// searched, folded, scrolled or changed the level, so it is laid out again before the next.
    private var isUsed = false
    private var isFlat = false
    var onSelect: (ModelPick) -> Void { order.onSelect }
    /// The party at the head of the list, for a chat or a message to be sent with.
    let partyLane = PartyLaneView()
    var partyWatch: PartyWatch?
    /// The icons the rows on show were drawn in.
    var drawnLooks = MarkLooks.current
    /// The party's slot the next pick fills, while the list answers for a slot and not for a chat.
    var filling: Int?
    /// Whether the party goes back to being arranged once the slot is filled.
    var resumesArranging = false
    /// Runs when the picker leaves the screen by any road — a pick, the close button, a swipe-down —
    /// so the caller stops watching a catalog nobody is looking at.
    var onClose: (() -> Void)?

    /// What the picker needs to speak for the chat that opened it: the model's name and levels for
    /// the effort strip, the level in force for the pairs a swipe pins, and how big the
    /// conversation is for the cost of switching.
    struct Dial {
        let modelName: String
        var chip: ModelChip? = nil
        /// The mark of the company that makes the model.
        var mark: MarkLook? = nil
        let options: [String]
        let agentOptions: [String]
        var effort: String?
        let contextTokens: Int?
        let onEffort: (String?) -> Void
        var modelID: String? = nil
    }

    /// Where the picker was opened from, which decides what a pick means and what the sheet says
    /// about it: a pick in a chat changes that chat, one from Home aims the message being written,
    /// and one from a server's own screen sets what that server runs by default. A pick from an
    /// answer's menu branches the chat from that question, on this machine or another. A pick from
    /// a party slot fills that slot, anywhere, and changes nothing else.
    enum Context {
        case chat, composer, serverDefault, branch, party

        var chooser: ChooserContext {
            switch self {
            case .chat: return .chat
            case .composer: return .composer
            case .serverDefault: return .serverDefault
            case .branch: return .branch
            case .party: return .party
            }
        }
    }

    var context: Context { filling == nil ? order.context : .party }
    var dial: Dial?
    let effortStrip = EffortStripView()
    var collectionView: UICollectionView!
    var dataSource: UICollectionViewDiffableDataSource<String, String>!
    let search = ModelPickerSearch()
    let machineStrip = ChipStripView()
    let doorStrip = ChipStripView()
    let consequence = UILabel()
    let above = BandView()
    let strips = UIStackView()
    var stripsSideBySide: [NSLayoutConstraint] = []
    var bandHeight: CGFloat = 0
    let bandMask = CALayer()
    let bandRoof = UIView()
    let bandEdge = UIView()
    /// What the bar's trailing end was last drawn for.
    private var barFace: [String] = []
    private var didScrollToSelected = false
    /// Whether the list may still be set at its top as the band and the week's column settle: true
    /// until the chooser is on screen, unless it opened on a row further down.
    private(set) var opensAtTop = true
    var sectionIDs: [String] = []
    var rowsByID: [String: ModelChooserRow] = [:]
    var masters: [MasterRow] { order.masters }
    var onMaster: ((MasterRow) -> Void)? { order.onMaster }
    var expertNote: String? { order.note }
    static let mastersSectionID = "masters"
    /// The week's own column, made the first time the screen is wide enough for one.
    var rail: ModelWeekRailView?
    static let masterNoteID = "master-note"

    init(order: ModelPickerOrder, ask: ModelChooserAsk) {
        self.order = order
        dial = order.dial
        worn = ask
        chooser = ModelChooserShelf.shared.take(ask)
        super.init(nibName: nil, bundle: nil)
    }

    convenience init(order: ModelPickerOrder) {
        self.init(order: order, ask: order.ask())
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Whether somebody has the list open.
    var isOut: Bool {
        let shown = navigationController ?? self
        return shown.parent == nil && shown.presentingViewController != nil
    }

    /// What keeps the sheet as it stands from being the one an order would have drawn, or nothing
    /// when it is that one.
    func stale(for next: ModelPickerOrder, ask: ModelChooserAsk) -> String? {
        if !isViewLoaded { return "never built" }
        if isUsed { return "used" }
        if !order.draws(as: next) { return "another chat" }
        if Date().timeIntervalSince(wornAt) >= ModelChooserShelf.goodFor { return "old" }
        return worn == ask ? nil : "another catalog"
    }

    /// Makes the sheet the one this order would have drawn, and answers what it had to be told
    /// again, if anything: nothing is drawn when it already is that one.
    @discardableResult
    func settle(on next: ModelPickerOrder, ask: ModelChooserAsk) -> String? {
        guard let reason = stale(for: next, ask: ask) else {
            order = next
            dial = next.dial
            return syncParty() ? "another party" : nil
        }
        let was = worn
        order = next
        dial = next.dial
        worn = ask
        wornAt = Date()
        isUsed = false
        didScrollToSelected = false
        opensAtTop = true
        guard isViewLoaded else {
            chooser = ModelChooserShelf.shared.take(ask)
            loadViewIfNeeded()
            return reason
        }
        leaveSearch()
        chooser = ModelChooserShelf.shared.take(ask)
        if !was.readsTheWeek(as: ask) { dropRail() }
        chooser.setLookInRail(rail?.isHidden == false)
        restParty()
        syncParty()
        syncBar()
        syncEffort()
        syncMachines()
        applySnapshot()
        collectionView.setContentOffset(
            CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
        return reason
    }

    func leaveSearch() {
        if search.isActive { search.isActive = false }
        if search.field.text?.isEmpty == false { search.field.text = "" }
        if !chooser.query.isEmpty { chooser.search("") }
    }

    /// The list made again from other catalogs, for a sheet that is on screen.
    func remake(from sources: [ModelSource]) {
        order.sources = sources
        order.dial = dial
        let was = worn
        worn = order.ask()
        chooser = worn.chooser()
        if !was.readsTheWeek(as: worn) { dropRail() }
        chooser.setLookInRail(rail?.isHidden == false)
    }

    /// The picker in its navigation, dressed for the screen it opens over: on an iPad held wide it
    /// takes the whole screen, as the Studio does, so the list, its bands and the week's column
    /// stand side by side; anywhere narrower it is a sheet that opens tall and can be pulled down
    /// to half.
    static func dressed(_ picker: ModelPickerViewController, over presenter: UIViewController) -> UINavigationController {
        let navigation = picker.navigationController ?? UINavigationController(rootViewController: picker)
        let width = presenter.view.window?.bounds.width ?? presenter.view.bounds.width
        if presenter.traitCollection.horizontalSizeClass == .regular, width >= railFrom {
            navigation.modalPresentationStyle = .fullScreen
            return navigation
        }
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.selectedDetentIdentifier = .large
            sheet.prefersGrabberVisible = true
        }
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        configureSearch()
        configureCollectionView()
        configureMachines()
        configureParty()
        restParty()
        syncParty()
        applySnapshot()
        isFlat = traitCollection.verticalSizeClass == .compact
        registerForTraitChanges([
            UITraitPreferredContentSizeCategory.self, UITraitVerticalSizeClass.self,
        ]) { (picker: ModelPickerViewController, before) in
            picker.reflow(from: before)
        }
    }

    /// Lays the bands and the rows out again for another type size or for a phone turned on its
    /// side. A sheet laid out off screen has no height class until it joins a window, and one that
    /// joins an upright one is already laid out for it.
    private func reflow(from before: UITraitCollection) {
        let flat = traitCollection.verticalSizeClass == .compact
        guard flat != isFlat
            || before.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
        else { return }
        isFlat = flat
        partyLane.isFlat = flat
        arrangeBand()
        syncMachines()
        applySnapshot(keepingScroll: true)
    }

    /// Before the bar was glass it laid a grey of its own and a line over the list, and the strips
    /// that stop under it are the list's colour: there the bar takes that colour too.
    private func blendBar() {
        if #available(iOS 26, *) { return }
        let plain = UINavigationBarAppearance()
        plain.configureWithOpaqueBackground()
        plain.backgroundColor = Theme.Color.groupedBackground
        plain.shadowColor = .clear
        navigationItem.standardAppearance = plain
        navigationItem.scrollEdgeAppearance = plain
    }

    /// What the list is for, where the search field says it: the model of a chat, or a slot's.
    func syncTitle() {
        title = filling.map { String(localized: "Slot \($0 + 1)") } ?? String(localized: "Model")
        search.field.placeholder =
            filling.map { Localized.text("Pick a model for slot %d", $0 + 1) }
            ?? String(localized: "Search models, providers, ids")
    }

    /// The bar's trailing end: the close button, and before it one menu with everything else the
    /// list can do, so the field keeps the width its words need. A search has only its way out.
    func syncBar() {
        let fold = chooser.foldAction
        let hasWeek = chooser.knowsTheWeek && rail?.isHidden != false
        let face = search.isActive ? ["search"] : ["list", fold?.title ?? "", "\(hasWeek)"]
        guard face != barFace else { return }
        barFace = face
        guard !search.isActive else {
            let cancel = UIBarButtonItem(
                systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.search.isActive = false })
            navigationItem.rightBarButtonItems = [cancel]
            return
        }
        var actions: [UIMenuElement] = []
        if let fold {
            actions.append(
                UIAction(
                    title: fold.title,
                    image: UIImage(
                        systemName: fold.collapses ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                ) { [weak self] _ in self?.foldAll(fold.collapses) })
        }
        if hasWeek {
            actions.append(
                UIAction(
                    title: String(localized: "This week on OpenRouter"),
                    image: UIImage(systemName: "chart.line.uptrend.xyaxis")
                ) { [weak self] _ in self?.openWeek() })
        }
        actions.append(UIAction.explain(.models, from: self))
        let more = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: actions))
        more.accessibilityLabel = String(localized: "More")
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close)), more,
        ]
    }

    private func foldAll(_ collapses: Bool) {
        guard chooser.setAllCollapsed(collapses) else { return }
        Theme.Haptics.selection()
        applySnapshot(keepingScroll: true)
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        isUsed = true
        scrollToSelected()
    }

    /// The row this chat runs, brought into view when the list opens: left where it is when the
    /// list's own top already shows it, so what leads the list (Worth a look, the pinned pairs)
    /// is not scrolled half under the band to centre a row that was in view anyway. Under the
    /// party's lane the list always opens at its top: what is left of a phone under the tiles is
    /// short enough for any row to be far down it.
    private func scrollToSelected() {
        guard partyLane.isHidden, !didScrollToSelected, let focused = chooser.focused, focused.isAuto == false else {
            return
        }
        didScrollToSelected = true
        guard let indexPath = dataSource.indexPath(for: focused.id) else { return }
        collectionView.layoutIfNeeded()
        if let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame {
            let inset = collectionView.adjustedContentInset
            let seen = collectionView.bounds.height - inset.top - inset.bottom
            if frame.maxY <= seen * openingReach { return }
        }
        opensAtTop = false
        collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
    }

    /// Only once it is out: a navigation controller laid out in a window for the first time gives the
    /// keyboard to its page, and one that is only waiting would take it from whoever is writing on the
    /// screen it waits under.
    override var canBecomeFirstResponder: Bool { isOut && HardwareKeys.shared.areAttached }

    override var inputView: UIView? { HardwareKeys.shared.blank(for: self) }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        opensAtTop = false
        ModelIntelDesk.shared.refreshIfStale()
        partyAppeared()
        if !search.isActive, !partyLane.isNaming { seizeKeys() }
    }

    /// How many screens down the selected row may sit before the list opens on it. While the week
    /// suggests a model, the list opens at its top on a short screen too, so the suggestion and the
    /// pinned models above the catalog are seen; the model in use is already named in the card
    /// above the list.
    private var openingReach: CGFloat {
        chooser.suggestion != nil ? 2 : 1
    }

    #if DEBUG
        /// A window turned a quarter by `TAILSCODE_WINDOW` would wear the portrait status bar down
        /// its side over the chooser held full screen, as the workspace under it goes without one.
        override var prefersStatusBarHidden: Bool {
            view.window.map { !$0.transform.isIdentity } ?? false
        }
    #endif

    private func configureSearch() {
        search.onChange = { [weak self] in self?.searched() }
        navigationItem.titleView = search.field
        syncTitle()
        blendBar()
    }

    override var keyCommands: [UIKeyCommand]? {
        var commands = partyKeys
        if chooser.showsMachines {
            commands += (1...min(9, chooser.machines.count)).map { digit in
                let command = UIKeyCommand(
                    title: chooser.machines[digit - 1].title, action: #selector(machineKey(_:)),
                    input: "\(digit)", modifierFlags: .control)
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }
        if chooser.showsDoors {
            commands += (0...min(9, chooser.doors.count)).map { digit in
                let title = digit == 0 ? String(localized: "All providers") : chooser.doors[digit - 1].title
                let command = UIKeyCommand(
                    title: title, action: #selector(doorKey(_:)),
                    input: "\(digit)", modifierFlags: .alternate)
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }
        return commands.isEmpty ? nil : commands
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitRail()
        fitBand()
        guard isOut, let navigation = navigationController, let window = view.window,
            navigation.modalPresentationStyle != .fullScreen
        else { return }
        ModelPickerShelf.learned(navigation.view.bounds.size, in: window)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        onClose?()
        partyLane.setOnStage(false)
        guard (navigationController ?? self).isBeingDismissed else { return }
        onClose = nil
        ModelPickerShelf.returned(self)
    }
}
