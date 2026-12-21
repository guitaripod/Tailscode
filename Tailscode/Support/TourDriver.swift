import MidgarCore
#if DEBUG
    import TailscodeCore
    import UIKit

    /// A touch-free walkthrough of the demo world, so the launch film is a scripted
    /// take that lands identically every run instead of a recording of someone's thumbs.
    ///
    /// The script is one build, start to finish — a feature is requested from the board,
    /// planned, escalated, approved, fanned out to subagents, answered on a second
    /// machine, compacted, and paid for — so every screen it opens is the next thing
    /// that build needs rather than an item on a checklist.
    ///
    /// Timing is written against the mock backend's own pacing: scripted transcripts
    /// repaint instantly, but a *sent* turn streams at human speed, so the sends are
    /// where the camera lingers.
    @MainActor
    final class TourDriver {
        private static var running: TourDriver?

        /// Screens consult this to trade UIKit's fixed-duration scrolls for eased,
        /// distance-aware ones while a take is being shot.
        private(set) static var isFilming = false

        static func start(in window: UIWindow) {
            AppPreferences.autoExpandThinking = true
            isFilming = true
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.run() }
        }

        /// The thirty-second take the App Store preview is cut from: the board, one sentence
        /// typed and sent, the answer streaming, the effort rail, an approval answered, and the
        /// Usage screen — the pitch in the order a person meets it. It is one pass and nothing in it
        /// waits for a person, so every run lands on the same frames.
        static func startPreview(in window: UIWindow) {
            AppPreferences.autoExpandThinking = true
            isFilming = true
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.preview() }
        }

        /// The take the fleet App Store preview is cut from: the Agents board and a peek at one
        /// working agent, a task typed into a local chat and answered, the party and its local
        /// slot, the GPU chat's table, and the month in numbers. It is one pass and nothing in it
        /// waits for a person.
        static func startFleet(in window: UIWindow) {
            AppPreferences.autoExpandThinking = true
            isFilming = true
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.fleet() }
        }

        /// Opens the Live Activity the preview's first seconds are filmed from. The card is the
        /// app's real one, started and written through `AppActivityController` for the demo's
        /// approval chat; the script that films it locks the simulator, then drops a file into
        /// `TAILSCODE_CUE_DIR` when the card should ask, so the Lock Screen is a recording of one
        /// real card ticking and then asking, with no server behind it. A card can only be started
        /// while the app is in front, so it is started before the lock and only written after it.
        /// Every card an earlier take left standing is taken down first.
        static func startLockWalk(in window: UIWindow) {
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.lockWalk() }
        }

        /// The board across both machines, moved the way the preview's camera moves it: the projects
        /// rail slid to the second machine's folders and the list eased down, with nothing typed.
        static func startBoardWalk(in window: UIWindow) {
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.boardWalk() }
        }

        /// Walks the composer through every state `/` can put it in, holding each one long enough
        /// to be photographed. The completion list is the one surface with no still of its own in
        /// the film, and its states — ranked, fuzzy, argument, unknown, catalog — are exactly the
        /// ones a screenshot proves and a unit test cannot.
        static func startSlashWalk(in window: UIWindow) {
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.slashWalk() }
        }

        /// Holds the model picker open in one of its shapes. A catalog of hundreds is read through
        /// more layouts than its first frame shows — what you reached for last repeated above its
        /// own family, a query that lands, a word nothing answers — and each is a shape the list has
        /// to survive rather than a state a unit test can photograph.
        static func startModelWalk(in window: UIWindow) {
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.modelWalk() }
        }

        /// Holds one of the design surfaces open — the brief being composed, or the board of
        /// alternatives it produces. Both are surfaces a unit test cannot photograph and a live
        /// design would cost minutes of somebody's machine to reach.
        static func startDesignWalk(in window: UIWindow) {
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.designWalk() }
        }

        static func startChatsWalk(in window: UIWindow) {
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.chatsWalk() }
        }

        /// Sends one message and walks away from the chat before the answer lands, so the turn ends
        /// with nobody reading it and its Live Activity settles instead of being read as it ended —
        /// the state of the card a person meets on the Lock Screen, and the one a screenshot has to
        /// be arranged for.
        static func startCardWalk(in window: UIWindow) {
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.cardWalk() }
        }

        /// Holds the demo's opencode chat in one of the states winding it back passes through: the
        /// notes its server wrote, the confirmation, and the banner with the words back in the
        /// composer. Each is a surface a unit test cannot photograph and a live server would have to
        /// be rewound to reach.
        static func startRevertWalk(in window: UIWindow) {
            let driver = TourDriver(window: window)
            running = driver
            Task { await driver.revertWalk() }
        }

        private let window: UIWindow

        private init(window: UIWindow) { self.window = window }

        private var workspace: WorkspaceSplitViewController? {
            window.rootViewController as? WorkspaceSplitViewController
        }

        /// The stack that holds Home and the conversation: the phone's only one, or on an iPad
        /// whichever the workspace is showing — its conversation column or its one-stack fold.
        private var nav: UINavigationController? {
            workspace?.tourStack ?? window.rootViewController as? UINavigationController
        }

        private var home: HomeViewController? {
            workspace?.home ?? nav?.viewControllers.first as? HomeViewController
        }

        private var chat: ChatViewController? {
            nav?.topViewController as? ChatViewController
        }

        private var list: SessionListViewController? {
            nav?.viewControllers.compactMap { $0 as? SessionListViewController }.last
                ?? (workspace?.isShowingColumns == true ? workspace?.chatList : nil)
        }

        private var presentedNav: UINavigationController? {
            window.rootViewController?.presentedViewController as? UINavigationController
        }

        private var settings: SettingsViewController? {
            SettingsViewController.root(in: window.rootViewController?.presentedViewController)
        }

        private var modelPicker: ModelPickerViewController? {
            presentedNav?.viewControllers.first as? ModelPickerViewController
        }

        private var subagentList: SubagentListViewController? {
            presentedNav?.viewControllers.first as? SubagentListViewController
        }

        private var topScrollView: UIScrollView? {
            let top = presentedNav?.topViewController ?? nav?.topViewController
            guard let root = top?.view else { return nil }
            return Self.firstScrollView(in: root)
        }

        private static func firstScrollView(in view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView { return scroll }
            for child in view.subviews {
                if let found = firstScrollView(in: child) { return found }
            }
            return nil
        }

        private func run() async {
            MidgarLog.info("tour: begin", category: .ui)
            await board()
            await oneSentence()
            await watchItWork()
            await escalate()
            await tailnet()
            await approve()
            await subagents()
            await questions()
            await seam()
            await budget()
            MidgarLog.info("tour: end", category: .ui)
        }

        /// About 29 seconds. Where it spends them: the board (0–4.5), a sentence sent and the answer
        /// arriving (4.5–16), the effort rail (16–19), an approval (19–26), the quotas (26–29).
        private func preview() async {
            MidgarLog.info("preview: begin", category: .ui)
            home?.tourResetBoard(seenAge: 300_000)
            await hold(1.5)
            await glide(home?.tourScrollView, by: 260, duration: 1.7)
            await hold(0.3)
            home?.tourAim(serverIndex: 0, directory: "/Users/demo/dev/pulse-server")
            await hold(0.8)

            home?.tourFocusComposer()
            await hold(0.6)
            await home?.tourType("Add a retry budget to the sync client", perCharacter: 0.045)
            await hold(0.6)
            home?.tourSendComposer()
            await hold(3.2)
            await glide(chat?.tourScrollView, by: -260, duration: 1.8)
            await hold(0.4)
            chat?.tourScrollToBottom()
            await hold(2.4)

            await chat?.tourDial("rail:ultracode")
            await hold(2.0)

            await popToHome(hold: 0.7)
            home?.openSession(withID: "demo-c3")
            await hold(1.6)
            await glide(chat?.tourScrollView, by: -400, duration: 1.5)
            await hold(0.5)
            chat?.tourAllowPermission()
            await hold(1.9)
            await popToHome(hold: 0.5)

            await glide(home?.tourScrollView, to: 4000, duration: 0.9)
            home?.pushUsage()
            await hold(2.2)
            await glide(topScrollView, by: 700, duration: 2.0)
            await hold(1.4)
            MidgarLog.info("preview: end", category: .ui)
        }

        private var arena: ArenaViewController? {
            presentedNav?.viewControllers.first as? ArenaViewController
        }

        /// About 30 seconds from the arena's first frame with its cast, which is what the cut keeps:
        /// the Agents arena, the peek of a working agent, Home, a task sent to a local chat and
        /// answered, the party and its local slot, the GPU chat, the month in numbers.
        private func fleet() async {
            MidgarLog.info("fleet: begin", category: .ui)
            home?.tourResetBoard(seenAge: 300_000)
            await fleetBoard()
            await fleetPeek()
            await fleetTask()
            await fleetParty()
            await fleetGPU()
            await fleetMonth()
            MidgarLog.info("fleet: end", category: .ui)
        }

        private func fleetBoard() async {
            home?.tourOpenAgents()
            await hold(5.9)
        }

        private func fleetPeek() async {
            arena?.tourOpenPeek(titled: "Fix reconnect test")
            await hold(2.2)
            await glide(arena?.tourPeekScrollView, by: 260, duration: 1.6)
            await hold(1.0)
            await arena?.tourDismissPeek()
            await hold(0.2)
            await dismissPresented()
            await hold(0.6)
        }

        private func fleetTask() async {
            home?.openSession(withID: "demo-o1")
            await hold(0.7)
            await chat?.tourType("Add a retry budget to the sync client", perCharacter: 0.032)
            await hold(0.3)
            chat?.tourDismissKeyboard()
            await hold(0.75)
            chat?.tourSend("Add a retry budget to the sync client")
            chat?.tourClearComposer()
            await hold(2.4)
        }

        private func fleetParty() async {
            await chat?.tourDial("fleetpartykeep")
            await hold(1.6)
            chat?.tourTakePartySlot(3)
            await hold(1.5)
        }

        private func fleetGPU() async {
            await popToHome(hold: 0.4)
            home?.openSession(withID: "demo-o5")
            await hold(0.5)
            chat?.tourBrain("open")
            await hold(1.0)
            chat?.tourBrain("rows")
            await hold(1.1)
            await glide(chat?.tourScrollView, by: 300, duration: 1.0)
            await hold(0.4)
        }

        private func fleetMonth() async {
            await popToHome(hold: 0.4)
            home?.pushUsage()
            await hold(0.9)
            await glide(topScrollView, by: 900, duration: 1.9)
            await hold(0.3)
        }

        /// 0.0–9.5 — the whole fleet on one board, then aim at the project this
        /// feature belongs in.
        private func board() async {
            home?.tourResetBoard(seenAge: 300_000)
            await hold(3.4)
            await glide(home?.tourScrollView, by: 300, duration: 2.4)
            await hold(0.5)
            home?.tourAim(serverIndex: 0, directory: "/Users/demo/dev/pulse-server")
            await hold(1.7)
        }

        /// 9.5–20.5 — one sentence typed into the board starts the work, and the next
        /// instruction is queued without waiting for the turn to finish.
        private func oneSentence() async {
            home?.tourFocusComposer()
            await hold(0.9)
            await home?.tourType("Add a retry budget to the sync client", perCharacter: 0.055)
            await hold(1.0)
            home?.tourSendComposer()
            await hold(3.4)
            await chat?.tourType("What breaks if the return type changes?", perCharacter: 0.04)
            chat?.tourSend("What breaks if the return type changes?")
            chat?.tourClearComposer()
            await hold(2.2)
        }

        /// 20.5–28.5 — the turn streaming: reasoning, plan, the suite running.
        private func watchItWork() async {
            await glide(chat?.tourScrollView, by: -300, duration: 2.1)
            await hold(0.6)
            chat?.tourScrollToBottom()
            await hold(3.4)
            await glide(chat?.tourScrollView, by: -240, duration: 1.9)
        }

        /// 28.5–42.0 — the next step is the hard part, so trade up the model, give the
        /// thread a name, and keep it.
        private func escalate() async {
            chat?.tourOpenCommandPalette()
            await hold(1.9)
            chat?.tourRunAppCommand("model")
            await hold(2.4)
            modelPicker?.tourSelect(matching: "claude-opus-4-8")
            await hold(1.3)
            chat?.tourDismissKeyboard()
            await hold(0.7)
            chat?.tourPromptRename(to: "Retry budget for the sync client")
            await hold(2.3)
            chat?.tourConfirmRename(to: "Retry budget for the sync client")
            await hold(1.9)
            chat?.tourToggleSaved()
            await hold(2.4)
            await popToHome(hold: 1.8)
        }

        /// 42.0–49.0 — before letting anything edit, check where it actually runs.
        private func tailnet() async {
            home?.tourOpenSettings()
            await hold(2.2)
            settings?.reveal(page: .tailnet)
            await hold(3.0)
            await dismissPresented()
            await hold(1.4)
        }

        /// 49.0–60.5 — an agent that stopped because it wants to change a file.
        private func approve() async {
            home?.openSession(withID: "demo-c3")
            await hold(2.1)
            await glide(chat?.tourScrollView, by: -430, duration: 1.9)
            await hold(2.6)
            await glide(chat?.tourScrollView, by: 430, duration: 1.5)
            await hold(0.5)
            chat?.tourAllowPermission()
            await hold(2.3)
            await popToHome(hold: 1.8)
        }

        /// 60.5–73.0 — the agents it spawned are rows inside the conversation that
        /// spawned them, reachable from an index that never leaves the thread.
        private func subagents() async {
            home?.openSession(withID: "demo-c2")
            await hold(2.1)
            await glide(chat?.tourScrollView, by: 300, duration: 1.9)
            await hold(0.5)
            chat?.tourPresentSubagents()
            await hold(2.1)
            subagentList?.tourSelect(0)
            await hold(5.0)
            await popToHome(hold: 1.8)
        }

        /// 73.0–85.5 — every conversation on both machines, and the one that is
        /// blocked on an actual question.
        private func questions() async {
            home?.tourPushChats()
            await hold(3.0)
            list?.tourOpen("demo-o2")
            await hold(3.2)
            chat?.tourPickQuestionOption(0)
            await hold(1.1)
            chat?.tourPickQuestionOption(3)
            await hold(1.3)
            chat?.tourSubmitQuestion()
            await hold(2.4)
            nav?.popViewController(animated: true)
            await hold(1.6)
        }

        /// 85.5–97.0 — a thread that outgrew its context days ago, and the summary it
        /// traded that context for.
        private func seam() async {
            list?.tourOpen("demo-c4")
            await hold(2.1)
            chat?.tourScrollToCompaction()
            await hold(3.0)
            chat?.tourOpenCompactionSummary()
            await hold(3.2)
            await dismissPresented()
            await hold(1.3)
            await popToHome(hold: 2.0)
        }

        /// 97.0–105.0 — the last question anyone running agents on three models asks.
        private func budget() async {
            await glide(home?.tourScrollView, to: 4000, duration: 1.5)
            home?.pushUsage()
            await hold(3.2)
            await glide(topScrollView, by: 240, duration: 2.2)
            await hold(3.0)
        }


        /// One state per launch, held open indefinitely — capturing a simulator screen costs tens
        /// of seconds, so a walk that steps itself would have moved on before the shutter closed.
        /// `TAILSCODE_SLASH_STATE` names which state to sit in.
        private func slashWalk() async {
            let state = ProcessInfo.processInfo.environment["TAILSCODE_SLASH_STATE"] ?? "all"
            MidgarLog.info("slashwalk: state=\(state)", category: .ui)
            await hold(2.0)
            home?.openSession(withID: "demo-c1")
            await hold(2.5)
            guard let draft = Self.slashDrafts[state] else {
                chat?.tourOpenCommandCatalog()
                MidgarLog.info("slashwalk: catalog open", category: .ui)
                return
            }
            chat?.tourSetDraft(draft)
            MidgarLog.info("slashwalk: draft=\(draft)", category: .ui)
        }

        private func modelWalk() async {
            let state = ProcessInfo.processInfo.environment["TAILSCODE_MODEL_STATE"] ?? "list"
            MidgarLog.info("modelwalk: state=\(state)", category: .ui)
            await hold(2.0)
            home?.openSession(withID: "demo-o1")
            await hold(2.5)
            chat?.tourRunAppCommand("model")
            await hold(1.5)
            guard let query = Self.modelQueries[state] else { return }
            modelPicker?.tourSearch(query)
            MidgarLog.info("modelwalk: query=\(query)", category: .ui)
        }

        /// The chat list's own surfaces, each held still long enough to be photographed: the
        /// sectioned list, a held selection with its verbs, and the new-conversation modal in both
        /// of the chooser's modes.
        private func designWalk() async {
            let state = ProcessInfo.processInfo.environment["TAILSCODE_DESIGN_STATE"] ?? "board"
            MidgarLog.info("designwalk: state=\(state)", category: .ui)
            await hold(2.0)
            home?.openSession(withID: "demo-c1")
            await hold(2.5)
            if state == "preflight" {
                chat?.tourPresentDesignPreflight("the composer, for what people actually use it for")
            } else {
                chat?.tourPresentDesignBoard()
            }
            MidgarLog.info("designwalk: settled", category: .ui)
        }

        private func cardWalk() async {
            let session = ProcessInfo.processInfo.environment["TAILSCODE_CARD_SESSION"] ?? "demo-c2"
            await hold(1.5)
            home?.openSession(withID: session)
            await hold(2.0)
            chat?.tourSend("Tighten the retry loop")
            await hold(0.4)
            await popToHome(hold: 1.0)
            MidgarLog.info("cardwalk: away from \(session)", category: .ui)
        }

        private func boardWalk() async {
            home?.tourResetBoard(seenAge: 300_000)
            await hold(1.8)
            await hold(0.5)
            await glide(home?.tourScrollView, by: 330, duration: 1.8)
            await hold(2.0)
            MidgarLog.info("boardwalk: settled", category: .ui)
        }

        private func lockWalk() async {
            let environment = ProcessInfo.processInfo.environment
            let session = environment["TAILSCODE_LOCK_SESSION"] ?? "demo-c3"
            let title = "Dark mode for the settings screen"
            let begun = Date()
            let task = UIApplication.shared.beginBackgroundTask(withName: "lockwalk")
            await hold(1.2)
            AppActivityController.shared.withdrawAll()
            await hold(0.8)
            AppActivityController.shared.start(
                sessionID: session, sessionTitle: title, serverName: "studio")
            await hold(3.0)
            AppActivityController.shared.update(
                sessionID: session,
                reading: LiveActivityReading(
                    detail: .tool, tool: "Read", toolCount: 6, startedAt: begun),
                title: title)
            MidgarLog.info("lockwalk: working for \(session)", category: .ui)
            await awaitCue("approval")
            AppActivityController.shared.update(
                sessionID: session,
                reading: LiveActivityReading(
                    detail: .approval, tool: "Edit", toolCount: 7, startedAt: begun),
                title: title)
            MidgarLog.info("lockwalk: asking for \(session)", category: .ui)
            await awaitCue("end")
            UIApplication.shared.endBackgroundTask(task)
        }

        /// Waits for the filming script to drop `name` into `TAILSCODE_CUE_DIR`, polling because
        /// a backgrounded simulator app has no other way to hear from the host.
        private func awaitCue(_ name: String) async {
            guard let directory = ProcessInfo.processInfo.environment["TAILSCODE_CUE_DIR"] else { return }
            let path = (directory as NSString).appendingPathComponent(name)
            while !FileManager.default.fileExists(atPath: path) {
                try? await Task.sleep(for: .milliseconds(80))
            }
        }

        private func revertWalk() async {
            let state = ProcessInfo.processInfo.environment["TAILSCODE_REVERT_STATE"] ?? "notes"
            MidgarLog.info("revertwalk: state=\(state)", category: .ui)
            await hold(1.5)
            home?.openSession(withID: "demo-o1")
            await hold(2.5)
            switch state {
            case "confirm":
                chat?.tourConfirmRevert(toMessageID: "o1u1")
            case "banner", "restored":
                chat?.tourRevert(toMessageID: "o1u1")
                await hold(2.0)
                chat?.tourScrollToBottom()
                if state == "restored" {
                    await hold(1.5)
                    chat?.tourRestoreRevert()
                    await hold(1.5)
                    chat?.tourScrollToBottom()
                }
            default:
                chat?.tourScrollToBottom()
            }
            MidgarLog.info("revertwalk: settled", category: .ui)
        }

        private func chatsWalk() async {
            let state = ProcessInfo.processInfo.environment["TAILSCODE_CHATS_STATE"] ?? "sections"
            MidgarLog.info("chatswalk: state=\(state)", category: .ui)
            await hold(1.5)
            home?.tourPushChats()
            await hold(2.0)
            switch state {
            case "select":
                list?.tourSelect(3)
            case "glide":
                await drift(list?.tourScrollView, duration: 5.5)
            case "newchat", "newchatquery", "newchatnormal", "newchatbrowse", "newchatbrowsefilter",
                "newchatbrowsedeep":
                list?.tourNewChat()
                await hold(1.5)
                if state == "newchatquery" { newChat?.tourType("dev") }
                if state == "newchatnormal" { newChat?.tourLeaveField() }
                if state.hasPrefix("newchatbrowse") {
                    newChat?.tourBrowse()
                    await hold(2.5)
                    if state == "newchatbrowsefilter" { folderBrowser?.tourType("de") }
                    if state == "newchatbrowsedeep" {
                        folderBrowser?.tourDescend()
                        await hold(1.5)
                        folderBrowser?.tourDescend()
                    }
                }
            default:
                break
            }
            MidgarLog.info("chatswalk: settled", category: .ui)
        }

        private var folderBrowser: FolderBrowserViewController? {
            presentedNav?.viewControllers.compactMap { $0 as? FolderBrowserViewController }.last
        }

        private var newChat: NewChatViewController? {
            presentedNav?.viewControllers.compactMap { $0 as? NewChatViewController }.last
        }

        private static let modelQueries: [String: String] = [
            "search": "son",
            "provider": "openai",
            "unknown": "zzz",
        ]

        private static let slashDrafts: [String: String] = [
            "all": "/",
            "prefix": "/co",
            "segment": "/open",
            "fuzzy": "/scrv",
            "args": "/goal ",
            "argstyped": "/goal the suite is green",
            "unknown": "/nonsense",
        ]

        private func hold(_ seconds: Double) async {
            try? await Task.sleep(for: .seconds(seconds))
        }

        private func popToHome(hold seconds: Double) async {
            nav?.popToRootViewController(animated: true)
            await hold(seconds)
        }

        private func dismissPresented() async {
            guard let presented = window.rootViewController?.presentedViewController else { return }
            await withCheckedContinuation { continuation in
                presented.dismiss(animated: true) { continuation.resume() }
            }
        }

        private func glide(_ scroll: UIScrollView?, by delta: CGFloat, duration: Double) async {
            guard let scroll else { return }
            await glide(scroll, to: scroll.contentOffset.y + delta, duration: duration)
        }

        /// Slides a list to its end by setting its offset on every frame of the screen, so each
        /// frame lays out the cells it shows; an animated offset jumps the model to the end at once
        /// and leaves the rows between unbuilt. Timed on the app's clock, so a slowed take slows it.
        private func drift(_ scroll: UIScrollView?, duration: Double) async {
            guard let scroll else { return }
            let start = scroll.contentOffset.y
            let end = max(
                start, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                let stepper = DriftStepper(scroll: scroll, from: start, to: end, duration: duration) {
                    done.resume()
                }
                stepper.begin()
            }
        }

        /// A camera move, not a flick: a fixed-duration eased slide with no deceleration
        /// tail, so the cut points are exactly where the script says they are.
        private func glide(_ scroll: UIScrollView?, to y: CGFloat, duration: Double) async {
            guard let scroll else { return }
            let top = -scroll.adjustedContentInset.top
            let bottom = max(
                top,
                scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            )
            let target = min(max(y, top), bottom)
            guard abs(target - scroll.contentOffset.y) > 1 else { return }
            await withCheckedContinuation { continuation in
                UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut]) {
                    scroll.contentOffset.y = target
                } completion: { _ in
                    continuation.resume()
                }
            }
        }
    }

    /// Steps one `drift` a frame at a time on the screen's own display link.
    @MainActor
    private final class DriftStepper: NSObject {
        private let scroll: UIScrollView
        private let from: CGFloat
        private let to: CGFloat
        private let duration: Double
        private let finished: () -> Void
        private var began: CFTimeInterval?
        private var link: CADisplayLink?
        private var keep: DriftStepper?

        init(scroll: UIScrollView, from: CGFloat, to: CGFloat, duration: Double, finished: @escaping () -> Void) {
            self.scroll = scroll
            self.from = from
            self.to = to
            self.duration = duration
            self.finished = finished
        }

        func begin() {
            keep = self
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        /// The share of the way covered at `t`: a quick start, an even pace, a quick stop, so no
        /// stretch of the slide moves by less than a pixel a frame.
        private static func travelled(_ t: Double) -> Double {
            let ramp = 0.12
            let cruise = 1 / (1 - ramp)
            if t < ramp { return cruise * t * t / (2 * ramp) }
            if t > 1 - ramp { return 1 - cruise * (1 - t) * (1 - t) / (2 * ramp) }
            return cruise * (t - ramp / 2)
        }

        @objc private func tick(_ link: CADisplayLink) {
            let now = MidgarFilmPace.appTime(link.targetTimestamp)
            let start = began ?? now
            began = start
            let t = min(1, (now - start) / duration)
            let bottom = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            scroll.contentOffset.y = from + (max(to, bottom) - from) * Self.travelled(t)
            guard t >= 1 else { return }
            link.invalidate()
            self.link = nil
            keep = nil
            finished()
        }
    }
#endif
