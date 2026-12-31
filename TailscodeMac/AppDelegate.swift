import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarCore
import MidgarUI
import TailscodeCore
import TailscodeMetal

/// Lifecycle only: activation, reconnect-on-active, and the one window controller that is the
/// app. Everything the window does lives in `MainWindowController`; the menu bar lives in
/// `MainMenu`.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var main: MainWindowController?
    private var proWeekObserver: NSObjectProtocol?
    private var menu: MainMenu?
    private var pendingLinks: [URL] = []

    /// Read before anything is built: whether this launch is the login item's decides whether the
    /// app shows its window or arrives as a menu bar item with nothing in the way.
    func applicationWillFinishLaunching(_ notification: Notification) {
        MacAgent.shared.captureLaunchEvent()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
            LiveShot.prepare()
        #endif
        TailscodeClientFeatures.declare()
        CastShelf.open()
        Task { await UploadDesk.shared.use(slimmer: AppleClipSlimmer(), hearer: ClipListener.device) }
        MacBridgeMove.start()
        MidgarLog.info("launch: Tailscode \(MacCLI.version)", category: .lifecycle)
        NeuralMetalContext.warm()
        ColosseumMetalView.prewarm()
        MeterRenderer.prewarm()
        LakeView.prewarm()
        MacAuraSpeaker.shared.warmIfOn()
        FlashingLights.follow()
        MeterStage.shared.stillWhen = { !MotionBudget.animationAllowed }
        ReviewPromptPolicy.migrateIfNeeded()
        Self.typeWhatIsTyped()
        NSApp.setActivationPolicy(MacShot.isRequested ? .accessory : .regular)
        MacAgent.shared.start()
        Self.forgetTheKeysForPanesThisCopyLacks()
        #if TAILSCODE_MAS
            Self.keepShortcutsWhereTheContainerCanReachThem()
            Self.forgetProviderKeysOnce()
        #endif
        SessionSeenStore.bootstrapIfNeeded()
        SessionMarkSync.shared.configure { profileID in
            await MainActor.run { ServerDirectory.shared.backend(forProfileID: profileID) }
        }
        ProjectIconDesk.shared.configure { profileID in
            await MainActor.run { ServerDirectory.shared.backend(forProfileID: profileID) }
        }
        MarkLookSync.shared.configure {
            await MainActor.run {
                let directory = ServerDirectory.shared
                return directory.servers.compactMap { profile in
                    directory.backend(for: profile).flatMap { MarkLookSync.Server(id: profile.id, backend: $0) }
                }
            }
        }
        PictureServers.shared.configure {
            await MainActor.run {
                let directory = ServerDirectory.shared
                return directory.servers.compactMap { PictureServer(profile: $0, password: directory.password(for: $0)) }
            }
        }
        DraftStore.warm()
        ThemeSelection.fallbackID = ThemeSelection.systemID
        ThemeSelection.welcome(newcomer: ServerDirectory.shared.savedProfiles.isEmpty)
        NSApp.appearance = MacTheme.Chrome.appearance
        MacTheme.Chrome.dressMidgar()
        Seatbelts.shared.start()
        CacheRelief.install()
        CacheRelief.watchAbsence()
        DeviceTeller.install()
        let controller = MainWindowController()
        main = controller
        DeviceTeller.answerIntents(for: controller)
        MacShot.stayUnseen()
        if MacAgent.shared.launchedAtLogin {
            controller.prepareForMenuBar()
        } else {
            controller.showWindow(nil)
        }
        #if DEBUG
            FrameWalk.startIfRequested(in: controller.window)
        #endif
        MacMenuBar.shared.start(hub: controller)
        PointerSweep.install()
        let menu = MainMenu(hub: controller)
        menu.install()
        self.menu = menu
        MacGameCenter.shared.start()
        MidgarCrashReplyBanner.install()
        TailscodeMidgar.shared.start()
        ProAccess.shared.start()
        ProStage.prepare(sellsPro: ProAccess.shared.sellsPro, isPro: ProAccess.shared.isPro)
        proWeekObserver = NotificationCenter.default.addObserver(
            forName: ProAccess.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.main?.presentProWeekEndIfDue() }
        }
        MacSummon.shared.start { [weak controller] in controller?.summonQuickAsk() }
        MacServices.shared.main = controller
        NSApp.servicesProvider = MacServices.shared
        NSUpdateDynamicServices()
        MacNotifier.shared.activate()
        MacNotifier.shared.onOpen = { [weak controller] sessionID in
            controller?.openSession(withID: sessionID)
        }
        MacNotifier.shared.onOpenUsage = { [weak controller] in controller?.presentUsageWindow() }
        if !MacShot.staysInTheChatWindow {
            MacModelNews.shared.start { [weak controller] in
                controller?.window?.makeKeyAndOrderFront(nil)
                controller?.transcript.composer.openModelParty()
            }
        }
        MacDeskSense.start()
        MacStudioNotices.shared.start(main: controller)
        ImageStudio.resume()
        ImageGenUpkeep.begin(also: {
            StudioClipFiles.prune()
            NamedMediaStore.prune()
        })
        FirstRunWindow.hooks = FirstRunWindow.Hooks(
            saved: { [weak controller] in
                Task { [weak controller] in await controller?.sidebar.refresh() }
            },
            landed: { [weak controller] landing in
                Task { [weak controller] in await controller?.land(on: landing) }
            },
            seePro: { [weak controller] in controller?.presentPro(placement: .onboarding) },
            openServer: { [weak controller] id in
                guard let controller else { return }
                ConnectLinkDoor.show(serverID: id, main: controller)
            })
        if !MacShot.staysInTheChatWindow, !holdsFirstRunBack, !MacAgent.shared.launchedAtLogin {
            FirstRunWindow.presentIfNeeded()
            DispatchQueue.main.async { [weak self] in self?.showMovingDayIfDue() }
        }
        openPendingLinks()
        guard !MacAgent.shared.launchedAtLogin else {
            MacShot.schedule()
            return
        }
        if !holdsActivationBack { NSApp.activate(ignoringOtherApps: true) }
        #if DEBUG
            LiveKeys.takeForReal()
        #endif
        openRequestedSession()
        openRequestedSurface()
        MacShot.schedule()
        #if DEBUG
            if DemoMode.isActive {
                ModelIntelDesk.shared.plant(ModelIntelDemo.book())
                Task { await DemoCatalogs.warm() }
            }
            DriveHooks.install(main: controller)
            FilmScenes.playIfRequested(in: controller)
            LiveShot.install()
        #endif
    }

    /// Whether this launch leaves whoever is at the Mac in the app they are in.
    private var holdsActivationBack: Bool {
        #if DEBUG
            if LiveShot.holdsBack("activation") { return true }
        #endif
        return MacShot.isRequested
    }

    /// Whether a launch that photographs itself keeps the first-run window away: a picture of a
    /// conversation has no use for the welcome that stands beside an empty machine list.
    private var holdsFirstRunBack: Bool {
        #if DEBUG
            LiveShot.holdsBack("first run")
        #else
            false
        #endif
    }

    /// A Spotlight result for a commit opens the chat that made it.
    func application(
        _ application: NSApplication, continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        guard let link = CommitSpotlight.link(from: userActivity),
            let chat = ShippedSpotlight.session(in: link.absoluteString)
        else { return false }
        main?.openSession(withID: chat.sessionID)
        return true
    }

    /// A `tailscode://` address opened from outside. One that arrives while the app is still
    /// starting waits until the main window exists, because first run and the alert for a
    /// refused link both stand on it.
    func application(_ application: NSApplication, open urls: [URL]) {
        pendingLinks.append(contentsOf: urls)
        openPendingLinks()
    }

    private func openPendingLinks() {
        guard let main, !pendingLinks.isEmpty else { return }
        let urls = pendingLinks
        pendingLinks = []
        ConnectLinkDoor.open(urls, main: main)
    }

    #if TAILSCODE_MAS
        /// The rebinding file, moved to where a sandboxed copy can both write it and be shown it.
        /// `~/.config/tailscode` is outside this app's container, so the store build keeps the same
        /// file in the Application Support folder the container does hold — set before anything
        /// loads a shortcut, which is the one moment the override is read.
        private static func keepShortcutsWhereTheContainerCanReachThem() {
            ShortcutSet.configDirectoryOverride = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
            ).first
        }

    #endif

    #if TAILSCODE_MAS
        /// Takes away the providers' keys an earlier store copy kept, which this one neither asks for
        /// nor reads (`ProviderKeys`).
        private static func forgetProviderKeysOnce() {
            let done = "providerKeys.retired"
            guard !UserDefaults.standard.bool(forKey: done) else { return }
            try? KeychainSecretStore().removeValue(for: "deepseek.apiKey")
            try? KeychainSecretStore().removeValue(for: "ollamaCloud.apiKey")
            UserDefaults.standard.set(true, forKey: done)
        }
    #endif

    /// The keys for panes this client does not contain. The registry is Core's and a package never
    /// sees an app target's compilation conditions, so the sheet would otherwise document panes
    /// that cannot be opened — and bind chords to nothing at all. The file tree is gone from both
    /// Mac builds.
    private static func forgetTheKeysForPanesThisCopyLacks() {
        ShortcutSet.unavailable = ["focus.files", "pane.files"]
    }

    /// `TAILSCODE_OPEN_SESSION=<id>` — the same headless hook the iOS harness has: land the
    /// window on one named chat once the listing exists, so a `--shot` can look at a
    /// conversation instead of the picker.
    private func openRequestedSession() {
        guard let id = ProcessInfo.processInfo.environment["TAILSCODE_OPEN_SESSION"] else {
            return
        }
        Task { [weak main] in
            try? await Task.sleep(for: .seconds(2))
            main?.openSession(withID: id)
            #if DEBUG
                guard let text = ProcessInfo.processInfo.environment["TAILSCODE_DRIVE_SEND"],
                    !text.isEmpty
                else { return }
                try? await Task.sleep(for: .seconds(5))
                main?.transcript.driveSend(text)
            #endif
        }
    }

    /// Two seconds, which is when a listing exists on an idle machine; a debug launch may ask for
    /// longer with `TAILSCODE_OPEN_DELAY` when the chat a surface belongs to is slower to arrive.
    private var surfaceDelay: Double {
        #if DEBUG
            return Double(ProcessInfo.processInfo.environment["TAILSCODE_OPEN_DELAY"] ?? "") ?? 2
        #else
            return 2
        #endif
    }

    /// `--open <surface>` — the same hook one step further in: land on a named window once the
    /// listing behind it exists, so `--shot` and `--tree` can look at a sheet or a panel rather
    /// than only at the window a launch already draws.
    private func openRequestedSurface() {
        guard let surface = MacShot.surface else { return }
        Task { [weak main] in
            try? await Task.sleep(for: .seconds(surfaceDelay))
            main?.openSurface(named: surface)
        }
    }

    /// A Mac that slept holds sockets that look alive and deliver nothing; coming back to the
    /// app is the moment to re-dial the stream and re-list the chats.
    func applicationDidBecomeActive(_ notification: Notification) {
        CommitSpotlight.cameForward(sources: ShippedSearch.Source.fleet)
        MacAgent.shared.read()
        ProAccess.shared.appBecameActive(
            savedServers: ServerDirectory.shared.savedProfiles.map(\.id).filter { !$0.hasPrefix(DemoWorld.profilePrefix) })
        main?.handleDidBecomeActive()
        main?.presentProWeekEndIfDue()
        showMovingDayIfDue()
        MacReviewPrompt.shared.appDidBecomeActive()
        let servers = ServerDirectory.shared.servers.compactMap { profile in
            ServerDirectory.shared.backend(for: profile).map { (profileID: profile.id, backend: $0) }
        }
        Task { await ModelCatalogFollow.catchUp(servers) }
        MarkLookSync.shared.schedule()
    }

    /// The moving day, when it is owed and the main window is there to hang it on: after launch,
    /// and again each time the app comes forward until it has been answered, which is how a copy
    /// started hidden at login gets to it.
    private func showMovingDayIfDue() {
        guard !MacShot.staysInTheChatWindow, !holdsFirstRunBack else { return }
        MovingDaySheet.presentIfDue(on: main?.window)
    }

    /// Switching away is the ordinary way this app stops being asked, and the one people do
    /// dozens of times a day: whatever is half-typed goes to disk here rather than waiting for
    /// the store's quiet moment to come around.
    func applicationWillResignActive(_ notification: Notification) {
        stashDrafts()
    }

    /// The last chance there is. Quitting must never be what eats a prompt, so every open pane's
    /// composer is written before the process goes.
    func applicationWillTerminate(_ notification: Notification) {
        MacDeskSense.leave()
        stashDrafts()
        CleanCache.shared.flush()
        main?.prepareToQuit()
    }

    /// Everything typed into this app is read by a machine — a prompt, a path, a shell command, an
    /// address — and a curly quote, an em dash or an autocorrected word is a different command.
    /// AppKit hands every text view the person's system-wide choices for those rewrites, so this
    /// app's own defaults say no to them once; a choice made later in Edit ▸ Substitutions is the
    /// app's own and is left alone.
    private static func typeWhatIsTyped() {
        let domain = Bundle.main.bundleIdentifier ?? "com.guitaripod.tailscode"
        let held = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        for key in [
            "NSAutomaticQuoteSubstitutionEnabled", "NSAutomaticDashSubstitutionEnabled",
            "NSAutomaticTextReplacementEnabled", "NSAutomaticSpellingCorrectionEnabled",
        ] where held[key] == nil {
            UserDefaults.standard.set(false, forKey: key)
        }
    }

    private func stashDrafts() {
        main?.stashComposerDrafts()
        DraftStore.flush()
        ImageStudio.awake?.flushDraft()
    }

    /// Closing the window puts the conversations away rather than ending them. A turn still running
    /// finishes and says so in a notification, the quick-ask chord keeps working from any app, and
    /// the Dock icon brings the same window back with every pane where it was — the way a chat
    /// app on the Mac behaves. Quitting is ⌘Q.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The Dock icon is the way back to a window that was closed: there is no File ▸ New Window to
    /// rebuild the hub from.
    func applicationShouldHandleReopen(
        _ sender: NSApplication, hasVisibleWindows: Bool
    ) -> Bool {
        main?.presentMainWindow()
        return true
    }

    /// What the Dock icon offers besides the windows it already lists: a new chat, a question and the
    /// Studio, each reachable while every window is closed.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let chat = NSMenuItem(
            title: Localized.text("New Chat"), action: #selector(dockNewChat), keyEquivalent: "")
        chat.target = self
        menu.addItem(chat)
        let ask = NSMenuItem(
            title: Localized.text("Quick Ask…"), action: #selector(dockQuickAsk), keyEquivalent: "")
        ask.target = self
        menu.addItem(ask)
        let studio = NSMenuItem(
            title: StudioEntryPoint.fullTitle, action: #selector(dockStudio), keyEquivalent: "")
        studio.target = self
        menu.addItem(studio)
        return menu
    }

    @objc private func dockNewChat() {
        main?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        _ = main?.perform(.newChat)
    }

    @objc private func dockQuickAsk() {
        main?.summonQuickAsk()
    }

    @objc private func dockStudio() {
        main?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        main?.presentStudio()
    }
}
