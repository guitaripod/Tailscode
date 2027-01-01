import MidgarBoardUI
import MidgarCore
import TailscodeCore
import CodingAgentKit
import CodingAgentKitApple
import UIKit
#if DEBUG
    import MidgarUI
#endif

@MainActor
final class AppCoordinator: NSObject {
    let window: UIWindow

    init(window: UIWindow) {
        self.window = window
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(connectionsDidChange),
            name: ConnectionController.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(controlRouteDidPark),
            name: UsageWidgetStore.controlRouteDidPark, object: nil)
    }

    func start() {
        guard LockedBoot.isOpen else {
            LockedBoot.whenOpen { [weak self] in self?.start() }
            return
        }
        #if DEBUG
            MidgarFilmPace.slowWindows()
            MidgarFrameWatch.shared.startIfRequested()
            FrameWalk.startIfRequested(in: window)
        #endif
        SessionSeenStore.bootstrapIfNeeded()
        NeuralMetalContext.warm()
        DraftStore.warm()
        UpdateMonitor.start()
        AppPreferences.adoptThemeDefaults()
        UsageWidgetStore.dropEstimates()
        #if DEBUG
            if let id = ProcessInfo.processInfo.environment["TAILSCODE_THEME"] {
                ThemeSelection.setThemeID(id)
            }
            if let face = ProcessInfo.processInfo.environment["TAILSCODE_APPEARANCE"],
                let appearance = ThemeAppearance(rawValue: face)
            {
                ThemeSelection.setAppearance(appearance)
            }
        #endif
        Theme.Chrome.adopt(window)
        Theme.Chrome.apply()
        #if DEBUG
            if CommandLine.arguments.contains(where: { $0.hasPrefix("--widget-preview") }) {
                window.rootViewController = UINavigationController(
                    rootViewController: WidgetPreviewViewController(
                        mode: .from(arguments: CommandLine.arguments)))
                window.makeKeyAndVisible()
                return
            }
            if CommandLine.arguments.contains(where: { $0.hasPrefix("--enhance-preview") }) {
                window.rootViewController = EnhancePreviewViewController()
                window.makeKeyAndVisible()
                return
            }
            if CommandLine.arguments.contains("--interrupted-preview") {
                window.rootViewController = InterruptedTurnPreviewViewController()
                window.makeKeyAndVisible()
                return
            }
            if CommandLine.arguments.contains(where: { $0.hasPrefix("--turn-cards-preview") }) {
                window.rootViewController = TurnCardsPreviewViewController()
                window.makeKeyAndVisible()
                return
            }
        #endif
        if CommandLine.arguments.contains("--demo"), !ConnectionController.shared.isDemoMode {
            ConnectionController.shared.enterDemoMode(forThisLaunch: true)
        }
        if ConnectionController.shared.isDemoMode { ModelIntelDesk.shared.plant(ModelIntelDemo.book()) }
        #if DEBUG
            AwayProbe.armIfAsked()
            seedDebugConnectionIfNeeded()
            ProAccess.shared.stageProWeekIfAsked(
                savedServers: ConnectionController.shared.savedProfiles.map(\.id).filter {
                    !$0.hasPrefix(DemoWorld.profilePrefix)
                })
            if ConnectionController.shared.isDemoMode {
                warmDemoCatalogs()
                AvatarDoor.stagePackIfAsked()
            }
            if DemoWorld.rangeDemoEnabled { seedDemoQuotasForRange() }
        #endif
        BridgeMoveDesk.shared.startForApp()
        route(animated: false)
        window.makeKeyAndVisible()
        #if DEBUG
            sizeWindowForVerificationIfAsked()
        #endif
        UpdateMonitor.checkIfDue()
        DispatchQueue.main.async { [weak self] in
            self?.isStanding = true
            self?.deliverParkedConnectLink()
            self?.showMovingDayIfDue()
        }
        SessionMarkSync.shared.configure { profileID in
            await MainActor.run {
                let controller = ConnectionController.shared
                return controller.profiles.first { $0.id == profileID }
                    .flatMap { controller.makeBackend(for: $0) }
            }
        }
        ProjectIconDesk.shared.configure { profileID in
            await MainActor.run {
                let controller = ConnectionController.shared
                return controller.profiles.first { $0.id == profileID }
                    .flatMap { controller.makeBackend(for: $0) }
            }
        }
        MarkLookSync.shared.configure {
            await MainActor.run {
                let controller = ConnectionController.shared
                return controller.profiles.compactMap { profile in
                    controller.makeBackend(for: profile).flatMap { MarkLookSync.Server(id: profile.id, backend: $0) }
                }
            }
        }
        FirstPictureGate.introduceServers()
        if let parked = PendingRoute.take() { deliver(parked) }
        #if DEBUG
            if let raw = ProcessInfo.processInfo.environment["TAILSCODE_OPEN_URL"],
                let url = URL(string: raw)
            {
                deliver(url)
            }
            if let sessionID = ProcessInfo.processInfo.environment["TAILSCODE_OPEN_SESSION"] {
                deliver(URL(string: "tailscode://session/\(sessionID)")!)
            }
            if let folder = ProcessInfo.processInfo.environment["TAILSCODE_HANDOFF"] {
                let files = (try? FileManager.default.contentsOfDirectory(
                    at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil))?
                    .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
                receive(opened: files)
            }
            if ProcessInfo.processInfo.environment["TAILSCODE_SELFTEST_CHAT"] == "1" {
                let failures = ChatSpacing.selfCheck()
                MidgarLog.info(
                    failures.isEmpty
                        ? "CHAT_SELFTEST_OK" : "CHAT_SELFTEST_FAIL " + failures.joined(separator: "; "), category: .chat)
            }
            if ProcessInfo.processInfo.environment["TAILSCODE_SELFTEST_PREVIEW"] == "1" {
                let failures = PreviewDemo.selfCheck()
                MidgarLog.info(
                    failures.isEmpty
                        ? "PREVIEW_SELFTEST_OK" : "PREVIEW_SELFTEST_FAIL " + failures.joined(separator: "; "), category: .ui)
            }
            if ShareCardChecks.isEnabled {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    await ShareCardChecks.run()
                }
            }
            if CommandLine.arguments.contains("--preview") || CommandLine.arguments.contains("--preview-live") {
                openPreviewForDebug()
            }
            let duoScreen = ProcessInfo.processInfo.environment["TAILSCODE_DUO_SCREEN"]
            if CommandLine.arguments.contains("--usage") || duoScreen == "usage" {
                openUsageForDebug()
            }
            if CommandLine.arguments.contains("--analytics") || duoScreen == "analytics" {
                openAnalyticsForDebug()
            }
            let wantsAgentPeek = CommandLine.arguments.contains("--agent-peek")
            if CommandLine.arguments.contains("--agents") || wantsAgentPeek {
                openAgentsForDebug(peek: wantsAgentPeek)
            }
            if CommandLine.arguments.contains("--car") { openCarForDebug() }
            if let fixture = ProcessInfo.processInfo.environment["TAILSCODE_SHARE_SCREEN"] {
                openShareForDebug(fixture: fixture)
            }
            if CommandLine.arguments.contains("--video") || duoScreen == "forgesweep" {
                openVideoForDebug(staging: nil)
            }
            if duoScreen == "designboard" { TourDriver.startDesignWalk(in: window) }
            if let state = ProcessInfo.processInfo.environment["TAILSCODE_VIDEO_STATE"] {
                openVideoForDebug(staging: state)
            }
            if let slug = ProcessInfo.processInfo.environment["TAILSCODE_SETTINGS_SECTION"] {
                openSettingsForDebug(slug: slug)
            }
            if let state = ProcessInfo.processInfo.environment["TAILSCODE_SHIPPED"] {
                openShippedForDebug(state: state)
            }
            JournalViewController.openForDebug { [weak self] in self?.home }
            if ProcessInfo.processInfo.environment["TAILSCODE_GIT_STRATA"] != nil {
                openGitStrataForDebug()
            }
            if CommandLine.arguments.contains("--tour") { TourDriver.start(in: window) }
            if CommandLine.arguments.contains("--preview-tour") {
                TourDriver.startPreview(in: window)
            }
            if CommandLine.arguments.contains("--fleet-tour") {
                TourDriver.startFleet(in: window)
            }
            LockScreenShot.startIfAsked()
            ChatOpenBench.runIfRequested(in: window)
            StreamBench.runIfRequested(in: window)
            FilmScenes.runIfRequested(in: window)
            PickerBench.runIfRequested(in: window)
            ViewerBench.runIfRequested(in: window)
            ActivitySoak.runIfRequested()
            if CommandLine.arguments.contains("--lockwalk") {
                TourDriver.startLockWalk(in: window)
            }
            if CommandLine.arguments.contains("--boardwalk") {
                TourDriver.startBoardWalk(in: window)
            }
            if CommandLine.arguments.contains("--slashwalk") {
                TourDriver.startSlashWalk(in: window)
            }
            if CommandLine.arguments.contains("--modelwalk") {
                TourDriver.startModelWalk(in: window)
            }
            if CommandLine.arguments.contains("--chatswalk") {
                TourDriver.startChatsWalk(in: window)
            }
            if CommandLine.arguments.contains("--designwalk") {
                TourDriver.startDesignWalk(in: window)
            }
            if CommandLine.arguments.contains("--settingswalk") {
                SettingsWalk.start(in: window)
            }
            if CommandLine.arguments.contains("--cardwalk") {
                TourDriver.startCardWalk(in: window)
            }
            if CommandLine.arguments.contains("--revertwalk") {
                TourDriver.startRevertWalk(in: window)
            }
        #endif
    }

    #if DEBUG
        /// Opens Settings at a page on launch, so each page can be screenshotted
        /// without driving touches.
        /// `TAILSCODE_SETTINGS_SECTION=<page>` opens Settings on a page. Four slugs name a screen
        /// one press past a page, because a picture of it should not need a finger:
        /// `live-activity`, `theme`, `ears` and `quota-unit`.
        private func openSettingsForDebug(slug: String) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                let deeper: (page: SettingsViewController.Page, screen: UIViewController)?
                switch slug {
                case "live-activity": deeper = (.notifications, LiveActivityLookViewController())
                case "theme": deeper = (.appearance, ThemePickerViewController())
                case "ears": deeper = (.chat, DictationEarsViewController())
                case "quota-unit": deeper = (.appearance, QuotaUnitViewController())
                default: deeper = nil
                }
                guard let deeper else {
                    self?.openSettings(page: SettingsViewController.Page(slug: slug))
                    return
                }
                self?.openSettings(page: deeper.page)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    let presenter = self?.home?.navigationController ?? self?.home
                    guard
                        let nav = SettingsViewController.root(in: presenter?.presentedViewController)?
                            .deepestNavigation
                    else { return }
                    nav.pushViewController(deeper.screen, animated: false)
                }
            }
        }

        /// `--preview <asking|setup|starting|live|reconnecting|broken>` presents the preview viewer
        /// with a fixture state over whatever the app opened on; `--preview-live HOST:PORT:/folder`
        /// presents it against a real preview host.
        private func openPreviewForDebug() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                var top = self?.window.rootViewController
                while let presented = top?.presentedViewController { top = presented }
                guard let top else { return }
                PreviewDemo.presentIfAsked(from: top)
            }
        }

        /// The demo world's quotas live on its backend, and the chat reads the widget snapshot, so a
        /// range demo lands them there the way the live fetcher lands a real server's.
        private func seedDemoQuotasForRange() {
            Task {
                let backend = DemoWorld.claude
                var quotas: [UsageQuota] = []
                if let primary = try? await backend.usageQuota() { quotas.append(primary) }
                if let extra = try? await backend.additionalUsageQuotas() { quotas += extra }
                UsageWidgetStore.writeLive(quotas, reload: false)
            }
        }

        /// `TAILSCODE_GIT_STRATA=1` opens the repository panel on a fixture repository with every
        /// layer and every kind of row, as the sheet a chat presents it in.
        private func openGitStrataForDebug() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                let panel = GitStatusViewController(
                    staged: GitStrataDemo.state(),
                    context: GitStatusViewController.Context(
                        here: GitStrataDemo.here, place: "desk",
                        makers: { GitStrataDemo.makers() },
                        openChat: { maker in
                            MidgarLog.info("git strata opens \(maker.title)", category: .session)
                        }))
                let nav = UINavigationController(rootViewController: panel)
                nav.modalPresentationStyle = .pageSheet
                nav.sheetPresentationController?.detents = [.medium(), .large()]
                nav.sheetPresentationController?.selectedDetentIdentifier = .large
                nav.sheetPresentationController?.prefersGrabberVisible = true
                self?.window.rootViewController?.present(nav, animated: false)
            }
        }

        /// `TAILSCODE_SHIPPED=ranked` opens the search results on one state of the Shipped
        /// section, drawn with nothing real in it; `TAILSCODE_SHIPPED=peek-ranked` the chat list
        /// with that state in the card under its search field.
        private func openShippedForDebug(state: String) {
            if state.hasPrefix("peek") {
                let staged = ShippedDemo.State(rawValue: String(state.dropFirst(5))) ?? .plain
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    self?.home?.pushChats()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                        guard let root = self?.window.rootViewController else { return }
                        Self.chatList(in: root)?.stageShippedPeek(staged)
                    }
                }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.home?.navigationController?.pushViewController(
                    TranscriptSearchViewController(
                        query: ShippedDemo.query, sources: [],
                        staged: ShippedDemo.State(rawValue: state) ?? .plain
                    ) { _, _ in }, animated: false)
            }
        }

        private static func chatList(in controller: UIViewController) -> SessionListViewController? {
            if let list = controller as? SessionListViewController { return list }
            for child in controller.children + [controller.presentedViewController].compactMap({ $0 }) {
                if let found = chatList(in: child) { return found }
            }
            return nil
        }

        private func openUsageForDebug() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.home?.navigationController?.pushViewController(
                    UsageViewController(), animated: false)
            }
        }

        /// `TAILSCODE_WINDOW=1376x1032` lays the window out at that size, turned a quarter when it
        /// is wider than the screen, because a simulator in windowed mode refuses a programmatic
        /// rotation and no simctl command resizes a window — this is how the wide arrangements are
        /// photographed on a device that boots upright. A window narrower than 680 points is given
        /// the compact width an iPad gives a window that size, the halves and thirds of a split.
        private func sizeWindowForVerificationIfAsked() {
            guard let spec = ProcessInfo.processInfo.environment["TAILSCODE_WINDOW"] else { return }
            let sides = spec.split(separator: "x").compactMap { Double($0) }
            guard sides.count == 2 else { return }
            let screen = window.windowScene?.screen.bounds ?? window.bounds
            window.bounds = CGRect(x: 0, y: 0, width: sides[0], height: sides[1])
            window.center = CGPoint(x: screen.midX, y: screen.midY)
            if sides[0] > screen.width { window.transform = CGAffineTransform(rotationAngle: .pi / 2) }
            if sides[0] < 680 { window.rootViewController?.traitOverrides.horizontalSizeClass = .compact }
            window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
        }

        /// Opens the video surface with the board put into one named state, so every face it has
        /// — no renderer, a machine that did not answer, a render queued, running, saved, failed —
        /// can be photographed on a simulator with nothing on the other end. Naming `home` as the
        /// landing stages the render and stays put, which is how the mark Home wears while a
        /// render is out gets photographed.
        private func openVideoForDebug(staging state: String?) {
            if let seed = ProcessInfo.processInfo.environment["TAILSCODE_FORGE_SEED"] {
                ForgeRunner.shared.seedRenderers(seed)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                if let state { ForgeRunner.shared.stage(state) }
                guard ProcessInfo.processInfo.environment["TAILSCODE_VIDEO_SCROLL"] != "home"
                else { return }
                self?.home?.presentVideo()
            }
        }

        /// `--agents` opens the Colosseum and `--agent-peek` the closer look at a working agent; with
        /// `--demo` they watch the scripted cast and need no server.
        private func openAgentsForDebug(peek: Bool) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.home?.tourOpenAgents()?.openForDebug(peek: peek)
            }
        }

        /// `--car` opens car mode over Home; with `--demo` it hears the fictional board, and
        /// `TAILSCODE_CAR=moving|parked` holds the motion it reads.
        private func openCarForDebug() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let home = self?.home else { return }
                CarModePresenter.present(from: home)
            }
        }

        private func openAnalyticsForDebug() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.home?.navigationController?.pushViewController(
                    AnalyticsViewController(analytics: nil), animated: false)
            }
        }

        private func openShareForDebug(fixture: String) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let analytics = ShareFixtures.analytics(named: fixture),
                    let presenter = self?.home?.navigationController ?? self?.home
                else { return }
                ShareCardViewController.present(analytics, from: presenter)
            }
        }

        /// Asks each demo machine what it runs, so a chip, a party card or a chooser row names a model
        /// by its codename on the first frame instead of by its id until the catalog lands.
        private func warmDemoCatalogs() {
            for profile in DemoWorld.profiles {
                guard let backend = DemoWorld.backend(for: profile.id) else { continue }
                Task { await ModelCatalogStore.refresh(profileID: profile.id, backend: backend) }
            }
        }

        private func seedDebugConnectionIfNeeded() {
            let env = ProcessInfo.processInfo.environment
            guard let host = env["TAILSCODE_HOST"], let url = URL(string: host) else { return }
            let known = Set(ConnectionController.shared.profiles.map(\.baseURL))
            if known.contains(url) {
                MidgarLog.info("seed skipped — \(host) is already saved", category: .connection)
            } else {
                seed(id: "debug", url: url, password: env["TAILSCODE_PASSWORD"])
            }

            if let extra = env["TAILSCODE_HOST2"], let url2 = URL(string: extra), !known.contains(url2) {
                seed(id: "debug2", url: url2, password: env["TAILSCODE_PASSWORD2"])
            }
        }

        private func seed(id: String, url: URL, password: String?) {
            let name = url.host ?? id
            let profile = ConnectionProfile(id: id, name: name, backend: .claudeCode, baseURL: url)
            ConnectionController.shared.setOverridePassword(password, for: id)
            do {
                try ConnectionController.shared.save(profile, password: password, makeActive: id == "debug")
                MidgarLog.info("seed saved profile for \(name)", category: .connection)
            } catch {
                ConnectionController.shared.addDebugProfile(profile)
                if id == "debug" { ConnectionController.shared.setActive(id) }
                MidgarLog.error(
                    "seed keychain failed (\(error)); using in-memory profile",
                    category: .connection
                )
            }
        }

    #endif

    private var pendingSessionLink: (url: URL, parkedAt: Date)?
    private var pendingConnectLink: (url: URL, parkedAt: Date)?
    var pendingHandoff: (handoff: Handoff, parkedAt: Date)?
    private var isStanding = false
    private var pendingShortcut: ShortcutTarget?
    private var pendingDemoLanding = false
    private var isEnteringDemo = false

    /// The quick actions the Home screen offers on a long press. Every target
    /// lands on the same destination as its in-app tap; one that arrives before
    /// the main UI exists (a cold launch, or before any server is set up) is
    /// parked and delivered on the next route to Home, so a press is never
    /// dropped while the app is still standing up.
    @discardableResult
    func handleShortcut(_ item: UIApplicationShortcutItem) -> Bool {
        if MidgarBugBoard.handle(item) { return true }
        let target: ShortcutTarget
        switch item.type {
        case HomeQuickActions.newChat: target = .compose(draft: nil)
        case HomeQuickActions.usage: target = .usage
        case HomeQuickActions.quickAsk: target = .quickAsk(draft: nil)
        case HomeQuickActions.resume:
            guard let sessionID = item.userInfo?["sessionID"] as? String else { return false }
            target = .resume(sessionID: sessionID)
        default: return false
        }
        perform(target)
        return true
    }

    private enum ShortcutTarget {
        case compose(draft: String?)
        case saved
        case usage
        case quickAsk(draft: String?)
        case question(String, askedAt: Date)
        case partySlot(Int)
        case resume(sessionID: String)
        case agents
        case car
    }

    /// A spoken question parked behind setup is still the person's words when Home finally
    /// appears, but no longer a send they are waiting on: past this it lands in the box unsent.
    private static let questionHorizon: TimeInterval = 30

    private func perform(_ target: ShortcutTarget) {
        switch target {
        case .compose(let draft):
            if let home {
                home.focusComposer(draft: draft)
            } else {
                pendingShortcut = .compose(draft: draft)
            }
        case .saved:
            if let home { home.pushSaved() } else { pendingShortcut = .saved }
        case .usage:
            if let home { home.pushUsage() } else { pendingShortcut = .usage }
        case .quickAsk(let draft):
            if let home {
                if let draft {
                    home.presentQuickAsk(asking: draft, sends: false)
                } else {
                    home.presentQuickAsk()
                }
            } else {
                pendingShortcut = .quickAsk(draft: draft)
            }
        case .question(let question, let askedAt):
            guard let home else {
                pendingShortcut = .question(question, askedAt: askedAt)
                return
            }
            let fresh = Date().timeIntervalSince(askedAt) < Self.questionHorizon
            home.presentQuickAsk(asking: question, sends: fresh)
        case .partySlot(let number):
            if let home { home.takePartySlot(fromOutside: number) } else {
                pendingShortcut = .partySlot(number)
            }
        case .resume(let sessionID):
            if let home { home.openSession(withID: sessionID) } else {
                pendingShortcut = .resume(sessionID: sessionID)
            }
        case .agents:
            if let home { home.presentAgents() } else { pendingShortcut = .agents }
        case .car:
            guard CarModePresenter.isAvailable else {
                if let home { home.presentAgents() } else { pendingShortcut = .agents }
                return
            }
            if let home { home.presentCarMode() } else { pendingShortcut = .car }
        }
    }

    /// The root only ever changes across one boundary: having a server or not.
    /// Editing, renaming, or adding a second connection used to cross-dissolve a
    /// brand-new root and eject the user from Settings; now the screens listen
    /// for the change themselves and this only steps in when onboarding has to
    /// appear or disappear.
    @objc private func connectionsDidChange() {
        BridgeMoveDesk.shared.look(at: ConnectionController.shared.savedProfiles)
        guard !isEnteringDemo else { return }
        reconcileRoot()
    }

    /// The setup screen saves a server before it is done with it: Claude's sign-in and the
    /// machine's permissions come after the save, so the root waits for the screen's own
    /// `onConnected` instead of swapping out from under them.
    private var isSettingUp: Bool {
        guard let nav = window.rootViewController as? UINavigationController else { return false }
        return nav.viewControllers.contains { $0 is ServerSetupViewController }
    }

    private var showingMain = false

    /// Brings the root back in line with what this copy has saved. A launch can meet that data
    /// sealed and draw the welcome for a phone that never lost its servers, so the first moment
    /// the truth can be read again is also the moment to look. The setup screen and a presented
    /// modal keep the answer for when they close: swapping the root out from under one tears it
    /// down mid-interaction, and removing your last server is usually followed by adding another.
    func reconcileRoot() {
        guard LockedBoot.isOpen else { return }
        guard ConnectionController.shared.hasConnection != showingMain else { return }
        guard !isSettingUp, window.rootViewController?.presentedViewController == nil else { return }
        route(animated: true)
    }

    /// Routes `tailscode://session/<id>` (Live Activity tap) to that chat, and `tailscode://agents`
    /// to the Colosseum. Links that arrive before the session list exists are parked and
    /// delivered on the next route to the main UI; a link older than 30s is
    /// dropped rather than hijacking navigation long after the tap.
    func handle(_ url: URL) {
        if url.isFileURL { return receive(opened: [url]) }
        guard url.scheme == "tailscode" else { return }
        if url.host() == HandoffDrop.host {
            if let folder = HandoffDrop.folder(forLink: url), let handoff = HandoffIntake.take(drop: folder) {
                deliver(handoff)
            }
            return
        }
        if url.host() == "settings" {
            openSettings(page: SettingsViewController.Page(slug: url.lastPathComponent))
            return
        }
        if url.host() == "connect" {
            handleConnectLink(url)
            return
        }
        if url.host() == SetupReminder.route {
            resumeSetup(url)
            return
        }
        if url.host() == "compose" {
            let draft = PromptLink.text(in: url)
            MidgarLog.info("compose link carrying \(draft?.count ?? 0) characters", category: .lifecycle)
            perform(.compose(draft: draft))
            return
        }
        if url.host() == "saved" {
            perform(.saved)
            return
        }
        if url.host() == "agents" {
            perform(.agents)
            return
        }
        if url.host() == "ask" {
            let draft = PromptLink.text(in: url)
            MidgarLog.info("ask link carrying \(draft?.count ?? 0) characters", category: .lifecycle)
            perform(.quickAsk(draft: draft))
            return
        }
        if url.host() == "video" {
            guard let home else {
                pendingSessionLink = (url, Date())
                return
            }
            pendingSessionLink = nil
            home.presentVideo()
            return
        }
        if url.host() == "images" {
            guard home != nil || welcome != nil else {
                pendingSessionLink = (url, Date())
                return
            }
            pendingSessionLink = nil
            if let id = StudioCardLink.waiting(in: url) { StudioNotices.shared.stage(waiting: id) }
            if let home { home.presentImage() } else { welcome?.openStudio() }
            return
        }
        if url.host() == DownloadCardLink.host {
            guard let home else {
                pendingSessionLink = (url, Date())
                return
            }
            pendingSessionLink = nil
            if let id = DownloadCardLink.resuming(in: url) { DownloadCenter.shared.resume(id) }
            home.pushDownloads()
            return
        }
        if url.host() == "usage" {
            guard let home else {
                pendingSessionLink = (url, Date())
                return
            }
            pendingSessionLink = nil
            home.pushUsage()
            return
        }
        guard url.host() == "session" else { return }
        let sessionID = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let decoded = sessionID.removingPercentEncoding ?? sessionID
        guard !decoded.isEmpty else { return }
        MidgarLog.info(
            "session link opened \(decoded)\(home == nil ? ", parked until Home stands" : "")",
            category: .session)
        guard let home else {
            pendingSessionLink = (url, Date())
            return
        }
        pendingSessionLink = nil
        home.openSession(withID: decoded)
    }

    /// A pairing link the machine prints, opened from Messages, AirDrop or Notes. With no server
    /// the setup screen reads it; with servers a sheet asks before anything is added. A link that
    /// arrives before the UI is standing waits for it, and the log never carries the link itself,
    /// which can hold the machine's password.
    private func handleConnectLink(_ url: URL) {
        guard isStanding else {
            pendingConnectLink = (url, Date())
            return
        }
        let reading = ConnectLink.read(url: url)
        switch reading {
        case .link(let link): MidgarLog.info(
            "connect link opened: \(ConnectLink.logLine(link))",
            category: .lifecycle
        )
        case .rejected(let rejection):
            MidgarLog.info(
                "connect link opened: \(ConnectLink.logLine(rejection: rejection))",
                category: .lifecycle
            )
        }
        guard showingMain else {
            openSetup(with: url.absoluteString)
            return
        }
        guard home != nil else {
            pendingConnectLink = (url, Date())
            return
        }
        switch reading {
        case .link(let link): offerAddition(of: link, from: url)
        case .rejected(let rejection): presentRejection(rejection)
        }
    }

    /// The moving day, when it is owed and the app has a screen to put it on: at launch, and
    /// again each time the app comes forward until it has been answered.
    func showMovingDayIfDue() {
        guard isStanding else { return }
        MovingDayViewController.presentIfDue(from: window.rootViewController)
    }

    private func deliverParkedConnectLink() {
        guard let parked = pendingConnectLink else { return }
        pendingConnectLink = nil
        guard Date().timeIntervalSince(parked.parkedAt) < 60 else { return }
        handle(parked.url)
    }

    /// The reminder to connect a computer, pressed. Somebody who has one by now has nothing left to set up, and
    /// somebody in the demo sets theirs up over it.
    private func resumeSetup(_ url: URL) {
        guard isStanding else {
            pendingConnectLink = (url, Date())
            return
        }
        MidgarLog.info("setup reminder opened", category: .lifecycle)
        guard let welcome, let nav = welcome.navigationController else {
            guard EmptyWelcome.holdsNoRealServer(ConnectionController.shared.profiles) else { return }
            home?.presentServerSetup()
            return
        }
        guard nav.presentedViewController != nil else { return welcome.openSetup() }
        nav.dismiss(animated: true) { welcome.openSetup() }
    }

    private func openSetup(with text: String) {
        guard let welcome, let nav = welcome.navigationController else {
            MidgarLog.info(
                "connect link ignored, the welcome screen is not showing", category: .lifecycle)
            return
        }
        guard nav.presentedViewController != nil else {
            welcome.openSetup(link: text)
            return
        }
        nav.dismiss(animated: true) { welcome.openSetup(link: text) }
    }

    /// The page a copy with no server stands on, while it does.
    private var welcome: WelcomeViewController? {
        (window.rootViewController as? UINavigationController)?.viewControllers.first as? WelcomeViewController
    }

    private var topPresenter: UIViewController? {
        var top = window.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    private func offerAddition(of link: PairingLink, from url: URL) {
        Task { [weak self] in
            guard let self else { return }
            let flow = FirstRunFlow(platform: .current, mode: .addition, environment: .app())
            await flow.paste(url.absoluteString)
            switch await flow.plan.outcome {
            case .openExisting(let id):
                return self.openExisting(profileID: id)
            case .moved:
                return self.dismissAdditionSheet()
            case nil:
                break
            }
            self.dismissAdditionSheet()
            guard let presenter = self.topPresenter else { return }
            ServerAddition.request(from: presenter) {
                let sheet = AddMachineViewController(flow: flow, link: link)
                sheet.onOpenExisting = { [weak self] id in self?.openExisting(profileID: id) }
                let nav = UINavigationController(rootViewController: sheet)
                nav.modalPresentationStyle = .pageSheet
                nav.sheetPresentationController?.detents = [.medium(), .large()]
                presenter.present(nav, animated: true)
            }
        }
    }

    private func dismissAdditionSheet() {
        guard let nav = topPresenter as? UINavigationController,
            nav.viewControllers.first is AddMachineViewController
        else { return }
        nav.presentingViewController?.dismiss(animated: false)
    }

    private func presentRejection(_ rejection: ConnectLink.Rejection) {
        let message = ConnectLinkReading.rejection(rejection)
        let alert = UIAlertController(
            title: message.title, message: message.detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: Localized.text("OK"), style: .default))
        Theme.Haptics.warning()
        topPresenter?.present(alert, animated: true)
    }

    /// A link for a server that is already added opens that server's chats instead of adding it
    /// twice, and says why.
    private func openExisting(profileID: String) {
        guard let profile = ConnectionController.shared.profiles.first(where: { $0.id == profileID })
        else { return }
        let open = { [weak self] in
            guard let self else { return }
            self.home?.openServer(withID: profileID)
            ToastView(message: ConnectLinkReading.alreadyAdded(profile.name)).flash(
                in: self.window, above: self.window.safeAreaLayoutGuide.bottomAnchor, duration: 3)
        }
        guard let root = window.rootViewController, root.presentedViewController != nil else {
            open()
            return
        }
        root.dismiss(animated: true, completion: open)
    }

    /// A Control opens the app and leaves a route flag in the shared App Group
    /// (a custom URL scheme is unreliable from a Control). Consume it on foreground.
    /// The quick ask route goes through the same parking as a long-press, so a cold
    /// launch from Control Center still lands on the composer once Home exists.
    func handleControlRouteIfNeeded() {
        switch UsageWidgetStore.takePendingControlRoute() {
        case "usage": handle(URL(string: "tailscode://usage")!)
        case "ask": perform(.quickAsk(draft: nil))
        case "agents": perform(.agents)
        case "car": perform(.car)
        default: return
        }
    }

    /// Siri, a Shortcut or a Vocal Shortcut can run a control's intent while the app is already in
    /// front, and then no foreground ever comes to read the flag it left.
    @objc private func controlRouteDidPark() {
        handleControlRouteIfNeeded()
    }

    /// A parked notification link or a question spoken to Siri, Shortcuts or a Vocal Shortcut.
    func take(_ route: PendingRoute.Route) {
        switch route {
        case .link(let url): handle(url)
        case .question(let question): perform(.question(question, askedAt: Date()))
        case .partySlot(let number): perform(.partySlot(number))
        case .handoff(let handoff): deliver(handoff)
        }
    }

    /// The one Home this window has, held rather than found: on an iPad it moves between the
    /// conversation column and the one-stack arrangement as the window changes width, so no path
    /// through the view hierarchy reaches it every time.
    var home: HomeViewController? { showingMain ? mainHome : nil }
    private weak var mainHome: HomeViewController?

    /// What iPadOS keeps for this window when it puts it away: the conversation it was showing,
    /// so a window the system brings back opens on that chat rather than on Home. Each window of
    /// an iPad is its own place, and one showing a conversation is expected to be found showing it
    /// again; the phone launches to Home by design and keeps nothing.
    func restorationActivity() -> NSUserActivity? {
        guard showingMain,
            let workspace = window.rootViewController as? WorkspaceSplitViewController,
            let id = workspace.openConversationID,
            let url = SceneRouting.sessionURL(id)
        else { return nil }
        return SceneRouting.activity(for: url)
    }

    /// Opens Settings at a given page, so anything that finds a broken setting
    /// can point at the page that fixes it rather than describing where it lives.
    func openSettings(page: SettingsViewController.Page?) {
        guard let home else { return }
        let presenter = home.navigationController ?? home
        if let settings = SettingsViewController.root(in: presenter.presentedViewController) {
            if let page {
                settings.reveal(page: page)
            } else {
                settings.revealList()
            }
            return
        }
        guard presenter.presentedViewController == nil else { return }
        presentSettings(from: presenter, page: page)
    }

    private func route(animated: Bool) {
        showingMain = ConnectionController.shared.hasConnection
        if ThemeSelection.welcome(newcomer: !showingMain) { Theme.Chrome.apply() }
        let root = showingMain ? makeMain() : makeOnboarding()
        if animated {
            UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve) {
                self.window.rootViewController = root
            }
        } else {
            window.rootViewController = root
        }
        if pendingDemoLanding {
            pendingDemoLanding = false
            DispatchQueue.main.async { [weak self] in
                self?.mainHome?.openSession(withID: DemoWorld.landingSessionID)
            }
        }
        if let pending = pendingSessionLink {
            pendingSessionLink = nil
            if Date().timeIntervalSince(pending.parkedAt) < 30 {
                deliver(pending.url)
            }
        }
        if let pendingShortcut {
            self.pendingShortcut = nil
            perform(pendingShortcut)
        }
        if pendingConnectLink != nil, isStanding { deliverParkedConnectLink() }
        deliverParkedHandoff()
    }

    /// A link released by a root swap waits for the swap to finish. `route` is the one moment the
    /// window's root is being replaced — on a cold launch it has not even been made key yet — and
    /// navigating from inside it pushes onto a navigation controller whose view is not on screen,
    /// which is how a notification tap ends in an inconsistent stack rather than a chat.
    private func deliver(_ url: URL) {
        DispatchQueue.main.async { [weak self] in self?.handle(url) }
    }

    private func deliver(_ route: PendingRoute.Route) {
        DispatchQueue.main.async { [weak self] in self?.take(route) }
    }

    private func makeOnboarding() -> UIViewController {
        let welcome = WelcomeViewController()
        welcome.onConnected = { [weak self] in self?.route(animated: true) }
        welcome.onReturn = { [weak self] in self?.reconcileRoot() }
        welcome.onTryDemo = { [weak self] in
            guard let self else { return }
            self.pendingDemoLanding = true
            self.isEnteringDemo = true
            ConnectionController.shared.enterDemoMode()
            MidgarLog.info("demo mode entered from welcome", category: .lifecycle)
            self.isEnteringDemo = false
            self.route(animated: true)
        }
        let nav = UINavigationController(rootViewController: welcome)
        nav.navigationBar.prefersLargeTitles = true
        return nav
    }

    /// Every window is the workspace: columns when the window is wide enough for them, and the
    /// phone's one stack with Home at its root when it is not. An iPhone held upright is that
    /// stack and a large one turned on its side has the list beside the conversation; an iPhone on
    /// its outer display is the stack, opened out to its inner display it is the iPad's columns, and
    /// folded shut again the same view controllers fold back into the stack.
    private func makeMain() -> UIViewController {
        let home = HomeViewController()
        mainHome = home
        home.onOpenSettings = { [weak self, weak home] in
            guard let self, let home else { return }
            self.presentSettings(from: home.navigationController ?? home)
        }
        let traits = window.traitCollection
        return WorkspaceSplitViewController(
            home: home, startsCollapsed: traits.horizontalSizeClass == .compact)
    }

    private func presentSettings(
        from presenter: UIViewController, page: SettingsViewController.Page? = nil
    ) {
        let settings = SettingsViewController()
        settings.onFinish = { [weak self] in self?.reconcileRoot() }
        let cover: (Bool) -> Void = { [weak home = mainHome] covered in home?.setUnderSettings(covered) }
        if let window = presenter.view.window,
            SettingsSplitViewController.fits(
                windowWidth: window.bounds.width, sizeClass: window.traitCollection.horizontalSizeClass)
        {
            let split = SettingsSplitViewController(sidebar: settings, firstPage: page ?? .root)
            split.onCover = cover
            split.presentationController?.delegate = self
            presenter.present(split, animated: true)
            return
        }
        let nav = SettingsNavigationController(rootViewController: settings)
        if let page, page != .root {
            nav.pushViewController(SettingsViewController(page: page), animated: false)
        }
        nav.onCover = cover
        nav.presentationController?.delegate = self
        presenter.present(nav, animated: true)
    }
}

extension AppCoordinator: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        reconcileRoot()
    }
}
