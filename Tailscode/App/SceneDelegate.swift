import MidgarMediaUI
import MidgarUI
import TailscodeCore
import TailscodeMetal
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private(set) var coordinator: AppCoordinator?
    private var isColosseum = false

    /// Whether this scene is the app's own window and not a Colosseum in one of its own.
    var hostsApp: Bool { coordinator != nil }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        LockedBoot.open(forAWindow: true)
        let window = TouchReportingWindow(windowScene: windowScene)
        if ColosseumWindow.wants(connectionOptions, session: session) {
            installColosseum(in: window)
            return
        }
        #if DEBUG
            if let preview = AwayPreview.viewControllerIfRequested()
                ?? NoticeCardPreview.viewControllerIfRequested()
            {
                window.rootViewController = preview
                window.makeKeyAndVisible()
                self.window = window
                return
            }
        #endif
        LockedBoot.whenOpen { PadDriver.shared.start() }
        KeyboardClaim.watch()
        let coordinator = AppCoordinator(window: window)
        self.window = window
        self.coordinator = coordinator
        coordinator.start()
        Task { @MainActor in BrainPictures.prewarm() }
        ColosseumMetalView.prewarm()
        MeterRenderer.prewarm()
        MediaStageView.prewarm()
        LakeView.prewarm()
        LockedBoot.whenOpen { [weak coordinator] in
            guard let coordinator else { return }
            Self.route(connectionOptions, session: session, to: coordinator)
        }
    }

    /// Hands the links, files, shortcut and restored chat a scene connected with to its
    /// coordinator. A scene iOS prewarms before the first unlock meets a coordinator that has not
    /// started, and a link parked then would be dropped as stale long before the person unlocks, so
    /// this runs only once the launch has opened, right after the coordinator's own start.
    private static func route(
        _ connectionOptions: UIScene.ConnectionOptions, session: UISceneSession,
        to coordinator: AppCoordinator
    ) {
        let opened = connectionOptions.urlContexts.map(\.url)
        if let url = opened.first(where: { !$0.isFileURL }) {
            coordinator.handle(url)
        }
        let files = opened.filter(\.isFileURL)
        if !files.isEmpty { coordinator.receive(opened: files) }
        if let shortcut = connectionOptions.shortcutItem {
            coordinator.handleShortcut(shortcut)
        }
        if let activity = connectionOptions.userActivities.first,
            let url = SceneRouting.url(from: activity)
        {
            coordinator.handle(url)
        } else if connectionOptions.urlContexts.isEmpty, connectionOptions.shortcutItem == nil,
            let restored = session.stateRestorationActivity,
            let url = SceneRouting.url(from: restored)
        {
            coordinator.handle(url)
        }
    }

    func stateRestorationActivity(for scene: UIScene) -> NSUserActivity? {
        isColosseum ? ColosseumWindow.activity() : coordinator?.restorationActivity()
    }

    private func installColosseum(in window: UIWindow) {
        Theme.Chrome.adopt(window)
        Theme.Chrome.apply()
        window.rootViewController = ColosseumViewController(door: ColosseumDoor(nil, in: nil), standalone: true)
        window.makeKeyAndVisible()
        self.window = window
        isColosseum = true
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard let url = SceneRouting.url(from: userActivity) else { return }
        coordinator?.handle(url)
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(coordinator?.handleShortcut(shortcutItem) ?? false)
    }

    @available(iOS 26.0, *)
    func windowScene(
        _ windowScene: UIWindowScene, didUpdateEffectiveGeometry previousEffectiveGeometry: UIWindowScene.Geometry
    ) {
        guard !windowScene.effectiveGeometry.isInteractivelyResizing else { return }
        MidgarDisplayMove.perform(in: window)
        NotificationCenter.default.post(name: HandReach.didChange, object: windowScene)
    }

    /// Before iPadOS 26 a window moved across the screen is told through this one, which iPadOS 26
    /// replaced with the geometry update above and stopped calling.
    @available(iOS, introduced: 13.0, deprecated: 26.0)
    func windowScene(
        _ windowScene: UIWindowScene, didUpdate previousCoordinateSpace: any UICoordinateSpace,
        interfaceOrientation previousInterfaceOrientation: UIInterfaceOrientation,
        traitCollection previousTraitCollection: UITraitCollection
    ) {
        NotificationCenter.default.post(name: HandReach.didChange, object: windowScene)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        let opened = URLContexts.map(\.url)
        let files = opened.filter(\.isFileURL)
        if !files.isEmpty { coordinator?.receive(opened: files) }
        guard let url = opened.first(where: { !$0.isFileURL }) else { return }
        coordinator?.handle(url)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        LockedBoot.open(forAWindow: true)
        coordinator?.reconcileRoot()
        AppActivityController.shared.inFront = true
        DeskHold.shared.cameForward()
        UploadGrace.shared.cameForward()
        TurnWaitCenter.shared.cancelRenderWaits()
        ProAccess.shared.appBecameActive(savedServers: ConnectionController.shared.countedProfiles.map(\.id))
        Task { await AppActivityController.shared.catchUp() }
        NotificationManager.syncBadge()
        coordinator?.handleControlRouteIfNeeded()
        coordinator?.collectWaitingHandoff()
        coordinator?.showMovingDayIfDue()
        PushRegistrar.reregisterIfNeeded()
        BridgeMoveDesk.shared.look()
        UpdateMonitor.checkIfDue()
        ModelNewsSweep.cameForward()
        MarkLookSync.shared.schedule()
        HapticEngine.shared.prepare()
        CommitSpotlight.cameForward(sources: GitPanelSources.sources)
        #if DEBUG
            if let word = ProcessInfo.processInfo.environment["TAILSCODE_SPOTLIGHT_CHECK"] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
                    CommitSpotlight.verify(word: word)
                }
            }
        #endif
        ReviewPromptCoordinator.shared.appDidBecomeActive()
    }

    /// The last point at which a task handed to `TurnWaitCenter`'s background session starts like
    /// a foreground request rather than a merely discretionary one — after this, arming has to
    /// wait for whatever the system feels like giving it.
    func sceneWillResignActive(_ scene: UIScene) {
        AppActivityController.shared.inFront = false
        TurnWaitCenter.shared.armForBackground()
        DeskHold.shared.wentBack()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        UploadGrace.shared.wentBack()
        NotificationManager.syncBadge()
        UsageBackgroundRefresh.schedule()
        HapticEngine.shared.relinquish()
        CleanCache.shared.flush()
    }

    /// Answers whether the route was actually taken: a scene that exists before its coordinator
    /// does must say so, or the tap or the question that made it is silently dropped.
    @discardableResult
    func route(_ route: PendingRoute.Route) -> Bool {
        guard let coordinator else { return false }
        coordinator.take(route)
        return true
    }
}
