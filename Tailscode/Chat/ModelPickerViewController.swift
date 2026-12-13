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
    let onSelect: (ModelPick) -> Void
    var chooser: ModelChooser
    let quotas: [UsageQuota]
    let recents: [ModelSelection]
    /// Runs when the picker leaves the screen by any road — a pick, the close button, a swipe-down —
    /// so the caller stops watching a catalog nobody is looking at.
    var onClose: (() -> Void)?

    /// What the picker needs to speak for the chat that opened it: the model's name and levels for
    /// the effort strip, the level in force for the pairs a swipe pins, and how big the
    /// conversation is for the cost of switching.
    struct Dial {
        let modelName: String
        var chip: ModelChip? = nil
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

    let context: Context
    var dial: Dial?
    let effortStrip = EffortStripView()
    var collectionView: UICollectionView!
    var dataSource: UICollectionViewDiffableDataSource<String, String>!
    let search = UISearchController(searchResultsController: nil)
    let machineStrip = ChipStripView()
    let doorStrip = ChipStripView()
    let consequence = UILabel()
    let above = BandView()
    let strips = UIStackView()
    var stripsSideBySide: [NSLayoutConstraint] = []
    var bandHeight: CGFloat = 0
    var bandLift: CGFloat = 0
    var bandLastOffset: CGFloat = 0
    let bandMask = CALayer()
    private var didScrollToSelected = false
    /// Whether the list may still be set at its top as the band and the week's column settle: true
    /// until the chooser is on screen, unless it opened on a row further down.
    private(set) var opensAtTop = true
    var sectionIDs: [String] = []
    var rowsByID: [String: ModelChooserRow] = [:]
    /// The masters the chooser offers above the models, and what a pick of one does: a new task,
    /// carrying the chat it was opened from when there is one.
    var masters: [MasterRow] = []
    var onMaster: ((MasterRow) -> Void)?
    var expertNote: String?
    static let mastersSectionID = "masters"
    /// The week's own column, made the first time the screen is wide enough for one.
    var rail: ModelWeekRailView?
    var weekItem: UIBarButtonItem?
    static let masterNoteID = "master-note"

    init(
        sources: [ModelSource], selected: ModelSelection?, quotas: [UsageQuota] = [],
        recents: [ModelSelection] = RecentModelsStore.all(), dial: Dial? = nil,
        context: Context = .chat, onSelect: @escaping (ModelPick) -> Void
    ) {
        self.context = context
        self.dial = dial
        self.chooser = Self.makeChooser(
            sources: sources, selected: selected, recents: recents, quotas: quotas, dial: dial,
            context: context)
        self.onSelect = onSelect
        self.quotas = quotas
        self.recents = recents
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The list is told what the chat is doing — its level, and what each model can take — so a
    /// row can say what a pick would run at, and pinned pairs lead the list when there is a level
    /// to pair a model with. A server's own screen has neither: it sets a default, not a send.
    static func makeChooser(
        sources: [ModelSource], selected: ModelSelection?, recents: [ModelSelection],
        quotas: [UsageQuota], dial: Dial?, context: Context
    ) -> ModelChooser {
        ModelChooser(
            sources: sources, selected: selected, recents: recents, quotas: quotas,
            showsPairs: dial != nil && context != .serverDefault && context != .party,
            aim: dial.map { ChooserAim(effort: $0.effort, agentOptions: $0.agentOptions) })
    }

    /// The picker in its navigation, dressed for the screen it opens over: on an iPad held wide it
    /// takes the whole screen, as the Studio does, so the list, its bands and the week's column
    /// stand side by side; anywhere narrower it is a sheet that opens tall and can be pulled down
    /// to half.
    static func dressed(_ picker: ModelPickerViewController, over presenter: UIViewController) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: picker)
        let width = presenter.view.window?.bounds.width ?? presenter.view.bounds.width
        if presenter.traitCollection.horizontalSizeClass == .regular, width >= railFrom {
            navigation.modalPresentationStyle = .fullScreen
            return navigation
        }
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.selectedDetentIdentifier = .large
            sheet.prefersGrabberVisible = true
        }
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Model")
        view.backgroundColor = Theme.Color.groupedBackground
        var trailing = [UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))]
        if chooser.knowsTheWeek {
            let week = UIBarButtonItem(
                image: UIImage(systemName: "chart.line.uptrend.xyaxis"),
                primaryAction: UIAction { [weak self] _ in self?.openWeek() })
            week.accessibilityLabel = String(localized: "This week on OpenRouter")
            trailing.append(week)
            weekItem = week
        }
        navigationItem.rightBarButtonItems = trailing
        configureSearch()
        configureCollectionView()
        configureMachines()
        applySnapshot()
        ModelIntelDesk.shared.refreshIfStale()
        registerForTraitChanges([
            UITraitPreferredContentSizeCategory.self, UITraitVerticalSizeClass.self,
        ]) {
            (picker: ModelPickerViewController, _) in
            picker.arrangeBand()
            picker.syncMachines()
            picker.applySnapshot(keepingScroll: true)
        }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        scrollToSelected()
    }

    /// The row this chat runs, brought into view when the list opens: left where it is when the
    /// list's own top already shows it, so what leads the list (Worth a look, the pinned pairs)
    /// is not scrolled half under the band to centre a row that was in view anyway.
    private func scrollToSelected() {
        guard !didScrollToSelected, let focused = chooser.focused, focused.isAuto == false else {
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

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        opensAtTop = false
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
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = String(localized: "Search models, providers, ids")
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.preferredSearchBarPlacement = .stacked
    }

    override var keyCommands: [UIKeyCommand]? {
        var commands: [UIKeyCommand] = []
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
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        onClose?()
    }
}
