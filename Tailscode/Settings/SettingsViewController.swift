import CodingAgentKitApple
import MidgarBoardUI
import MidgarCore
import TailscodeCore
import UIKit

@MainActor
final class SettingsViewController: UIViewController {
    static let privacyURL = "https://midgarcorp.cc/tailscode/privacy"
    static let sourceURL = "https://github.com/guitaripod/Tailscode"

    /// Called once Settings is off screen. Removing the last server has to change
    /// the app's root, and doing that while this screen is still up would tear it
    /// down mid-interaction.
    var onFinish: (() -> Void)?

    let page: Page
    private var highlight: Item?
    var collectionView: UICollectionView!
    var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    var query = ""
    var notificationStatus: UNAuthorizationStatus?
    var tailnetAddress: String?
    var facts = SettingsFacts.read()
    var hasDeferredSnapshot = false
    var lastScrollAt: CFTimeInterval = 0
    var deskAnswer: DeskLookout.Answer?
    var deskAsked = false
    var deskTimer: Timer?
    var sidebarSelection: Item?

    /// A page of Settings, the first one unless told otherwise, optionally pointing at the row a
    /// search led to.
    init(page: Page = .root, highlight: Item? = nil) {
        self.page = page
        self.highlight = highlight
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = page.title
        view.backgroundColor = Theme.Color.groupedBackground
        if page == .root {
            navigationItem.largeTitleDisplayMode = .always
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                barButtonSystemItem: .done, target: self, action: #selector(done))
            configureSearch()
        } else {
            navigationItem.largeTitleDisplayMode = .never
            if let area = page.guideArea { explain(area) }
        }
        configure()
        applySnapshot()
        observe()
        repaintTilesOnTraitChange()
        refreshEnvironment()
        Task { await ServerHealthMonitor.checkAll() }
        UpdateMonitor.checkIfDue()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        facts = SettingsFacts.read()
        applySnapshot()
        refreshEnvironment()
        Task { await ServerHealthMonitor.checkAll() }
        followDesk()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        deskTimer?.invalidate()
        deskTimer = nil
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("settings")
        #if DEBUG
            if let seeded = ProcessInfo.processInfo.environment["TAILSCODE_SETTINGS_QUERY"],
                query.isEmpty
            {
                navigationItem.searchController?.searchBar.text = seeded
                query = seeded
                applySnapshot()
            }
            pushServerDetailForDebugIfNeeded()
        #endif
        guard let highlight else { return }
        self.highlight = nil
        flash(highlight)
    }

    #if DEBUG
        private var openedForDebug = false

        /// `icons:<company or ~model>[:<character>[:<decoration>]]` opens the picker on a maker, an agent or a
        /// model and wears what is named, as a hand would. `pack:<id>[:worn]` opens a pack, and
        /// `avatar:<name>[:<level, 1 to 5>]` one of its avatars with its pack worn.
        private func stageAvatars(_ plan: String) {
            let fields = plan.split(separator: ":").map(String.init)
            show(AvatarsViewController(), animated: false)
            if fields.count > 1, fields[0] == "pack", let pack = AvatarPack(rawValue: fields[1]) {
                if fields.last == "worn" { stageWearing(pack) }
                show(AvatarPackViewController(pack), animated: false)
                return
            }
            if fields.count > 1, fields[0] == "avatar", let avatar = MarkSubject.stagedMark(fields[1]) {
                avatar.pack.map(stageWearing)
                let page = AvatarViewController(avatar)
                show(page, animated: false)
                fields.dropFirst(2).first.flatMap(Int.init).flatMap(PowerTier.init(rawValue:)).map(page.stagedClimb)
                return
            }
            guard fields.count > 1, let subject = MarkSubject.staged(fields[1]) else { return }
            let isCorner = fields.count > 3 && fields[3] != "none"
            AvatarPickerViewController.present(subject, from: self, slot: isCorner ? .decoration : .icon)
            guard let choice = MarkSubject.stagedChoice(fields.dropFirst(2)) else { return }
            MarkLookStore.pose(MarkLooks.current)
            MarkLookStore.update { $0.set(choice, for: subject) }
        }

        private func stageWearing(_ pack: AvatarPack) {
            MarkLookStore.pose(MarkLooks.current)
            MarkLookStore.update { $0.pack = pack }
        }

        /// Opens a server's detail screen on launch so it can be screenshotted
        /// without driving touches. The value is a name prefix; empty takes the
        /// first saved server.
        private func pushServerDetailForDebugIfNeeded() {
            guard page == .root, navigationController?.viewControllers.count == 1, !openedForDebug
            else { return }
            openedForDebug = true
            let environment = ProcessInfo.processInfo.environment
            if let wanted = environment["TAILSCODE_OPEN_SERVER"],
                wanted.hasPrefix(UpdateFixtures.profilePrefix),
                let url = URL(string: "http://100.64.0.99:4098")
            {
                show(ServerDetailViewController(
                        profile: ConnectionProfile(
                            id: wanted, name: String(wanted.dropFirst(UpdateFixtures.profilePrefix.count)),
                            backend: .claudeCode, baseURL: url, username: "claude")), animated: false)
                return
            }
            if let wanted = environment["TAILSCODE_OPEN_SERVER"],
                let profile = ConnectionController.shared.profiles.first(where: {
                    wanted.isEmpty || $0.name.hasPrefix(wanted)
                })
            {
                show(ServerDetailViewController(profile: profile), animated: false)
                return
            }
            switch environment["TAILSCODE_OPEN_SCREEN"] {
            case "licenses":
                show(LicensesViewController(), animated: false)
            case "token":
                show(TailnetTokenViewController(), animated: false)
            case "logs":
                show(LogViewerViewController(), animated: false)
            case "haptics":
                show(HapticsViewController(), animated: false)
            case "power", "sounds":
                show(PowerLevelsViewController(), animated: false)
            case "icons":
                show(AvatarsViewController(), animated: false)
            case let screen? where ["icons:", "pack:", "avatar:"].contains(where: screen.hasPrefix):
                stageAvatars(screen)
            case "controller":
                show(ControllerViewController(), animated: false)
            case "colosseum":
                show(ColosseumStyleViewController(), animated: false)
            case "clean":
                show(CleanSettingsViewController(), animated: false)
            case "cloudPictures":
                show(CloudBalanceViewController(), animated: false)
            case "yourModel":
                show(YourModelViewController(), animated: false)
            case "yourModelSetup":
                YourModelSetupViewController.present()
            case "updates":
                show(UpdateCenterViewController(), animated: false)
            case "guide":
                show(FeatureGuideListViewController(), animated: false)
            case let screen? where screen.hasPrefix("guide:"):
                guard let area = FeatureArea(rawValue: String(screen.dropFirst(6))) else { return }
                show(FeatureGuideViewController(area: area), animated: false)
            case let screen?:
                if let page = Page(rawValue: screen) { open(page, animated: false) }
            default:
                break
            }
        }
    #endif

    private func observe() {
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(proStateChanged), name: ProAccess.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(healthChanged), name: ServerHealthMonitor.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(pushStatesChanged), name: PushRegistrar.didChangeStates,
            object: nil)
        center.addObserver(
            self, selector: #selector(connectionsChanged), name: ConnectionController.didChange,
            object: nil)
        center.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(
            self, selector: #selector(themeChanged), name: ThemeSelection.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(updatesChanged), name: UpdateMonitor.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(rulesChanged), name: NoticeRulesKeys.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(cleanChanged), name: CleanSetting.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(powerChanged), name: PowerStore.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(iconsChanged), name: MarkLookStore.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(usageMetersChanged), name: QuotaBoardStore.didChange,
            object: nil)
        center.addObserver(
            self, selector: #selector(moneyChanged), name: MoneySetting.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(colosseumChanged), name: ColosseumStyleStore.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(updatesChanged), name: CloudDesk.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(bugBoardChanged), name: MidgarBugBoard.didChange, object: nil)
    }

    /// Marcus answered, or the answer was read.
    @objc private func bugBoardChanged() { reconfigure([.bugBoard]) }

    @objc private func usageMetersChanged() {
        reconfigure([.usageMeterTheme, .toggle(.usageMeterMuted)])
    }

    @objc private func moneyChanged() { reconfigure([.currency, .quotaUnit]) }

    @objc private func cleanChanged() { reconfigure([.clean]) }

    @objc private func iconsChanged() { reconfigure([.icons]) }

    @objc private func powerChanged() { reconfigure([.power]) }

    @objc private func colosseumChanged() { reconfigure([.colosseum]) }

    /// A rule changed somewhere else — a chat muted from its menu while this page is open — and
    /// the page that lists them says so at once.
    @objc private func rulesChanged() {
        guard page == .notifications else { return }
        scheduleSnapshot()
        reconfigure([.noticeSummary, .deskStatus])
    }

    /// The software row and the per-server marks are the same fact seen at two widths, so one
    /// answer landing repaints both. The cloud's row comes and goes with the server's answer too.
    @objc private func updatesChanged() { scheduleSnapshot() }

    @objc private func themeChanged() {
        reconfigure([.appearance])
    }

    /// The tiles are drawn in the theme's own colours and at the text size, so a window that
    /// changes either repaints every row; light and dark need nothing, each tile carrying both.
    private func repaintTilesOnTraitChange() {
        registerForTraitChanges([ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self]) {
            (controller: SettingsViewController, _: UITraitCollection) in
            controller.applySnapshot()
        }
    }

    /// The two facts that live outside the app — the system notification
    /// permission and whether the tailnet is up — and so can change while
    /// Settings is open.
    func refreshEnvironment() {
        tailnetAddress = TailnetStatus.localAddress()
        Task { [weak self] in
            let status = await NotificationManager.authorizationStatus()
            guard let self else { return }
            self.notificationStatus = status
            self.reconfigure([
                .notificationPermission, .backgroundRefresh, .tailnetStatus, .page(.tailnet),
            ])
        }
    }

    @objc private func appDidBecomeActive() {
        refreshEnvironment()
        Task { await ServerHealthMonitor.checkAll() }
    }

    @objc private func proStateChanged() { reconfigure([.pro]) }

    @objc private func healthChanged() { scheduleSnapshot() }

    @objc private func pushStatesChanged() { scheduleSnapshot() }

    @objc private func connectionsChanged() { scheduleSnapshot() }
}
