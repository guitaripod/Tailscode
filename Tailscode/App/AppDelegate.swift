import CodingAgentKit
import MidgarCore
import MidgarUI
import TailscodeCore
import TailscodeMetal
import UIKit
import WidgetKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        TailscodeLogging.configure()
        TailscodeClientFeatures.declare()
        MidgarLog.info("didFinishLaunching", category: .lifecycle)
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        UsageBackgroundRefresh.register()
        LockedBoot.begin(application) { [self] in boot(application) }
        return true
    }

    /// Everything a launch does that reads what the app has saved, which `LockedBoot` holds back
    /// while a restarted phone has not been unlocked. What iOS wants in place before a launch
    /// returns (the notification delegate, the background task's registration) is not here.
    private func boot(_ application: UIApplication) {
        let lockGuard = BackgroundTaskLockGuard(application: application)
        UsageWidgetStore.installSuspensionGuard(lockGuard)
        #if DEBUG
            lockGuard.holdProvidersLockIfAsked()
        #endif
        ReviewPromptPolicy.migrateIfNeeded()
        RetiredProviderKeys.clearOnce()
        LiveActivitySettings.suiteName = UsageWidgetStore.suiteName
        CastShelf.open()
        Task { await UploadDesk.shared.use(slimmer: AppleClipSlimmer(), hearer: ClipListener.device) }
        FieldMetrics.shared.start()
        #if DEBUG
            MainSampler.startIfAsked()
        #endif
        MainStallMonitor.shared.start()
        MemoryRelief.install()
        DevicePainting.install()
        DeviceTeller.install()
        ShortcutSet.configDirectoryOverride = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask
        ).first
        ShortcutSet.unavailable = ShortcutRegistry.appActionIDs
        MidgarCrashReplyBanner.install()
        TailscodeMidgar.shared.start()
        ProAccess.shared.start()
        ProStage.prepare(sellsPro: ProAccess.shared.sellsPro, isPro: ProAccess.shared.isPro)
        GameCenterCoordinator.shared.startWhenIdle()
        StudioNotices.shared.start()
        StudioAway.shared.start()
        StudioAlarm.shared.start()
        StudioActivity.shared.start()
        ImageGenUpkeep.begin(also: {
            StudioClipFiles.prune()
            ImageExport.prune()
            NamedMediaStore.prune()
            DispatchQueue.main.async { MainThread.call { DownloadCenter.shared.prune() } }
        })
        AuraSpeaker.shared.warmIfOn()
        FlashingLights.follow()
        NotificationManager.registerCategories()
        NotificationManager.syncBadge()
        #if DEBUG
            NoticeDebug.runIfRequested()
            DownloadDebug.runIfRequested()
            ChatRebuildBench.runIfRequested()
            GistDeviceBench.runIfRequested()
            CleanDeviceBench.runIfRequested()
            HoldingMotesBench.runIfRequested()
            MeterBench.runIfRequested()
            FaceAuraBench.runIfRequested()
            HeatBench.startIfAsked()
            LiveActivityBench.runIfRequested()
        #endif
        NotificationCenter.default.addObserver(
            forName: ActivityInbox.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { NotificationManager.syncBadge() }
        }
        QuotaWorthStore.lend(to: UsageWidgetStore.suiteName)
        NotificationCenter.default.addObserver(
            forName: MoneySetting.didChange, object: nil, queue: .main
        ) { _ in
            QuotaWorthStore.lend(to: UsageWidgetStore.suiteName)
            WidgetCenter.shared.reloadTimelines(ofKind: UsageWidgetStore.kind)
        }
        TailscodeShortcuts.updateAppShortcutParameters()
        NotificationCenter.default.addObserver(
            forName: ModelParty.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { TailscodeShortcuts.updateAppShortcutParameters() }
        }
        Task { await AppActivityController.shared.adoptStanding() }
        AppActivityController.observeStarts()
        AppActivityController.observeAuthorization()
        AppActivityController.observeReads()
        AppActivityController.observeLeaving()
        LiveActivityStartToken.observe()
        NotificationCenter.default.addObserver(
            forName: ProAccess.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { PushRegistrar.rulesChanged() }
        }
        TurnWaitCenter.shared.start()
        DownloadCenter.shared.start()
        UsageBackgroundRefresh.schedule()
        application.registerForRemoteNotifications()
    }

    /// The system relaunched or resumed this process to deliver what a background `URLSession`
    /// finished while it wasn't running: one or more armed turn waits, or the last piece of a download.
    /// The completion handler is `TurnWaitCenter`'s or `DownloadCenter`'s own to call, once everything
    /// this wake delivered has become a notification, a settled Live Activity and a file in its place.
    func application(
        _ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard LockedBoot.isOpen else { return completionHandler() }
        MidgarLog.info("handleEventsForBackgroundURLSession: \(identifier)", category: .lifecycle)
        if let download = DownloadTransfer.download(in: identifier) {
            DownloadCenter.shared.awaitBackgroundEvents(of: download, completion: completionHandler)
        } else if identifier == TurnWaitCenter.sessionIdentifier {
            TurnWaitCenter.shared.awaitBackgroundEvents(completion: completionHandler)
        } else {
            completionHandler()
        }
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        MidgarLog.info("push: received APNs device token", category: .connection)
        PushRegistrar.register(tokenHex: token)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        MidgarLog.error(
            "push: remote-notification registration failed: \(error.localizedDescription)", category: .connection)
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard LockedBoot.isOpen else {
            completionHandler(.noData)
            return
        }
        let read = NoticeWithdrawal.sessions(inPush: userInfo)
        guard read.isEmpty else {
            nonisolated(unsafe) let complete = completionHandler
            Task { @MainActor in
                let taken = await NotificationManager.withdrawDelivered(sessionIDs: read)
                MidgarLog.info(
                    "push: \(taken) notice(s) taken down, their chats read elsewhere",
                    category: .connection)
                complete(taken > 0 ? .newData : .noData)
            }
            return
        }
        let applied = UsagePushPayload.apply(userInfo: userInfo)
        MidgarLog.info(
            "push: silent notification applied \(applied) usage snapshot(s)", category: .connection)
        if applied > 0 {
            let providers = UsagePushPayload.providers(from: userInfo)
            Task { @MainActor in
                UsageWarnings.evaluate(providers: providers)
                let names = Set(providers.map(\.providerName))
                RangeRecorder.observe(
                    quotas: UsageWidgetStore.cachedQuotas().filter { names.contains($0.providerName) })
            }
        }
        nonisolated(unsafe) let complete = completionHandler
        Task { @MainActor in
            await NotificationManager.refreshBadge()
            complete(applied > 0 ? .newData : .noData)
        }
    }

    /// The menu bar an iPad (and a Mac running the iPad app) shows. Every item rides the same
    /// `tailscode://` routes the rest of the app already answers, delivered to the frontmost
    /// window's coordinator.
    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main else { return }
        builder.remove(menu: .format)
        let chat = UIMenu(
            options: .displayInline,
            children: [
                UIKeyCommand(
                    title: String(localized: "New Chat"), action: #selector(menuNewChat),
                    input: "n", modifierFlags: .command),
                UIKeyCommand(
                    title: String(localized: "Quick Ask"), action: #selector(menuQuickAsk),
                    input: "n", modifierFlags: [.command, .shift]),
            ])
        let places = UIMenu(
            options: .displayInline,
            children: [
                UIKeyCommand(
                    title: String(localized: "Saved Chats"), action: #selector(menuSaved),
                    input: "s", modifierFlags: [.command, .alternate]),
                UIKeyCommand(
                    title: "Colosseum", action: #selector(menuAgents),
                    input: "a", modifierFlags: [.command, .alternate]),
                UIKeyCommand(
                    title: String(localized: "Usage"), action: #selector(menuUsage),
                    input: "u", modifierFlags: [.command, .alternate]),
            ])
        builder.insertChild(chat, atStartOfMenu: .file)
        builder.insertChild(places, atStartOfMenu: .view)
        insertSettings(into: builder)
        insertStudio(into: builder)
        insertShortcutsHelp(into: builder)
    }

    /// Settings under ⌘, are this app's own. The system's item opens the app's page in the iPad's Settings
    /// with the same key, and of two items with one key only the system's is shown, so it stays below
    /// without it.
    private func insertSettings(into builder: any UIMenuBuilder) {
        let own = UIKeyCommand(
            title: String(localized: "Settings…"), action: #selector(menuSettings), input: ",",
            modifierFlags: .command)
        guard builder.menu(for: .preferences) != nil else {
            builder.insertSibling(UIMenu(options: .displayInline, children: [own]), afterMenu: .about)
            return
        }
        builder.replaceChildren(ofMenu: .preferences) { items in
            [own]
                + items.map { item in
                    guard let command = item as? UIKeyCommand, let action = command.action else { return item }
                    return UICommand(
                        title: command.title, image: command.image, action: action,
                        propertyList: command.propertyList)
                }
        }
    }

    /// The Studio's own keys while it is in front. Find has nothing to look through there, and its
    /// Use Selection for Find is the same ⌘E that writes the words out.
    private func insertStudio(into builder: any UIMenuBuilder) {
        guard let studio = StudioScreen.menuBar() else { return }
        builder.remove(menu: .find)
        builder.insertSibling(studio, afterMenu: .view)
    }

    /// The cheatsheet every key in the app is derived from belongs in Help, which is where a
    /// person with a keyboard in front of them looks for what the keys do.
    private func insertShortcutsHelp(into builder: any UIMenuBuilder) {
        let command = UIKeyCommand(
            title: String(localized: "Keyboard Shortcuts"), action: #selector(menuShortcuts),
            input: "/", modifierFlags: .command)
        guard builder.menu(for: .help) != nil else {
            builder.insertSibling(
                UIMenu(title: String(localized: "Help"), children: [command]), afterMenu: .view)
            return
        }
        builder.insertChild(
            UIMenu(options: .displayInline, children: [command]), atEndOfMenu: .help)
    }

    @objc private func menuNewChat() { PendingRoute.deliver(URL(string: "tailscode://compose")!) }
    @objc private func menuQuickAsk() { PendingRoute.deliver(URL(string: "tailscode://ask")!) }
    @objc private func menuSaved() { PendingRoute.deliver(URL(string: "tailscode://saved")!) }
    @objc private func menuAgents() { PendingRoute.deliver(URL(string: "tailscode://agents")!) }
    @objc private func menuUsage() { PendingRoute.deliver(URL(string: "tailscode://usage")!) }
    @objc private func menuSettings() {
        PendingRoute.deliver(URL(string: "tailscode://settings")!)
    }

    @objc private func menuShortcuts() {
        let root = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .first
        guard let root else { return }
        ShortcutCheatsheetViewController.present(from: root.frontmostPresented)
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }
}
