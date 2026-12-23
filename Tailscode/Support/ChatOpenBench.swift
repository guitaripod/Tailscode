import AgentTestSupport
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore
import UIKit

#if DEBUG
    /// `TAILSCODE_BENCH_OPEN=<turns>x<cycles>` pushes a conversation of that many turns onto the
    /// phone's stack and pops it again, `cycles` times, through the same navigation controller a
    /// finger uses, and writes what each trip cost the main thread to the `performance` log: the
    /// longest single run-loop turn and the sum of the turns longer than a frame between the push
    /// and the moment the chat appeared, the same two figures for the second after it settled and
    /// for the pop, what the pop gesture recogniser said at rest, and how many of the chat's views
    /// were still alive a moment after it left. Any survivor ends the run with
    /// `CHAT_LIFETIME_FAIL`, which is the check that a popped chat is really released.
    ///
    /// `TAILSCODE_BENCH_SCENARIO` stages a state before the pop (`keyboard` focuses the composer,
    /// `stream` leaves a turn running, `send` sends a message at the end of the conversation and
    /// writes what the rise and the answer after it cost the main thread) and `TAILSCODE_BENCH_SWIPE=1` waits for a real edge swipe
    /// sent from outside instead of popping by call. `TAILSCODE_BENCH_LIVE=<sessionID>` opens a real
    /// conversation and watches it; with `TAILSCODE_BENCH_SCROLL=1` the probe scrolls its transcript
    /// up and down a screen at a time while the turn streams, so a live brain's steps and a moving
    /// page are measured together.
    @MainActor
    final class ChatOpenBench {
        private static var running: ChatOpenBench?

        static func runIfRequested(in window: UIWindow) {
            if let session = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_LIVE"] {
                let bench = ChatOpenBench(window: window, turns: 0, cycles: 0)
                running = bench
                Task { await bench.watchLive(sessionID: session) }
                return
            }
            guard let value = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_OPEN"] else {
                return
            }
            let parts = value.split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return }
            let bench = ChatOpenBench(window: window, turns: parts[0], cycles: parts[1])
            running = bench
            Task { await bench.run() }
        }

        private let window: UIWindow
        private let turns: Int
        private let cycles: Int
        private var observer: CFRunLoopObserver?
        private var turnStart: CFAbsoluteTime = 0
        private var turnCPU: UInt64 = 0
        private var longestCPU = 0.0
        private var cpuTotal = 0.0
        private var bigTurns: [Int] = []
        private var longest = 0.0
        private var slowTotal = 0.0
        private var slowCount = 0
        private var busyTotal = 0.0
        private var windowStart = CFAbsoluteTimeGetCurrent()

        private struct WeakView {
            weak var view: UIView?
            let name: String
        }

        private func census(of root: UIView) -> [WeakView] {
            var found: [WeakView] = []
            var pending = [root]
            while let next = pending.popLast() {
                found.append(WeakView(view: next, name: String(describing: type(of: next))))
                pending.append(contentsOf: next.subviews)
            }
            return found
        }

        private func chromeCensus(of root: UIView) -> String {
            var views = 0
            var constraints = 0
            var byName: [String: Int] = [:]
            var pending = [root]
            while let next = pending.popLast() {
                views += 1
                constraints += next.constraints.count
                byName[String(describing: type(of: next)), default: 0] += 1
                if next is UICollectionView {
                    pending.append(contentsOf: next.subviews.filter { !($0 is UICollectionViewCell) })
                } else {
                    pending.append(contentsOf: next.subviews)
                }
            }
            let top = byName.sorted { $0.value > $1.value }.prefix(10)
                .map { "\($0.key)=\($0.value)" }.joined(separator: ",")
            return "views=\(views) constraints=\(constraints) \(top) parts[\(chromeParts(of: root, depth: 2))]"
        }

        /// What the screen under the chat brings back into the window on the way out, cells and all:
        /// views and constraints by the part or the cell that holds them, the heaviest first.
        private func weight(of root: UIView) -> String {
            var parts: [String: (count: Int, views: Int, constraints: Int)] = [:]
            func add(_ view: UIView, to part: String) {
                parts[part, default: (0, 0, 0)].views += 1
                parts[part, default: (0, 0, 0)].constraints += view.constraints.count
                for inner in view.subviews {
                    let heads = inner is UICollectionViewCell || view === root
                    let name = heads ? String(describing: type(of: inner)) : part
                    if heads { parts[name, default: (0, 0, 0)].count += 1 }
                    add(inner, to: name)
                }
            }
            add(root, to: "root")
            let total = parts.values.reduce((0, 0)) { ($0.0 + $1.views, $0.1 + $1.constraints) }
            return "views=\(total.0) constraints=\(total.1) "
                + parts.sorted { $0.value.constraints > $1.value.constraints }
                .map { "\($0.key)x\($0.value.count):\($0.value.views)v/\($0.value.constraints)c" }.joined(separator: " ")
        }

        /// What each part of the chat's chrome weighs, two levels down: its type, whether it can
        /// be seen, and how many views and constraints it brings to every push.
        private func chromeParts(of root: UIView, depth: Int) -> String {
            root.subviews.filter { !($0 is UICollectionViewCell) }.map { part in
                var views = 0
                var constraints = 0
                var pending = [part]
                while let next = pending.popLast() {
                    views += 1
                    constraints += next.constraints.count
                    pending.append(contentsOf: next.subviews.filter { !($0 is UICollectionViewCell) })
                }
                let seen = part.isHidden || part.alpha == 0 ? "hidden" : "shown"
                let inner = depth > 1 && views > 12 ? "{\(chromeParts(of: part, depth: depth - 1))}" : ""
                return "\(type(of: part)):\(seen):\(views)v/\(constraints)c\(inner)"
            }.joined(separator: " ")
        }

        private func survivors(of census: [WeakView], chat: WeakChat) -> String {
            let alive = census.filter { $0.view != nil }
            var byName: [String: Int] = [:]
            for item in alive { byName[item.name, default: 0] += 1 }
            let top = byName.sorted { $0.value > $1.value }.prefix(6)
                .map { "\($0.key)=\($0.value)" }.joined(separator: ",")
            return "controller=\(chat.value == nil ? "freed" : "ALIVE") views=\(alive.count)/\(census.count) \(top)"
        }

        private struct WeakChat {
            weak var value: ChatViewController?
        }

        private init(window: UIWindow, turns: Int, cycles: Int) {
            self.window = window
            self.turns = turns
            self.cycles = cycles
        }

        private var stack: UINavigationController? {
            (window.rootViewController as? WorkspaceSplitViewController)?.tourStack
        }

        /// Opens a conversation of the connected server the way a tap on its row does and probes
        /// the transcript for the rest of the run: what a return to a big chat costs against a real
        /// machine, with its real stream and real reconnects.
        private func watchLive(sessionID: String) async {
            try? await Task.sleep(for: .seconds(6))
            watchRunLoop()
            guard let stack, let home = stack.viewControllers.first as? HomeViewController else {
                MidgarLog.info("bench live: no home", category: .performance)
                return
            }
            home.openSession(withID: sessionID)
            var chat: ChatViewController?
            for _ in 0..<600 {
                try? await Task.sleep(for: .milliseconds(100))
                if let top = stack.topViewController as? ChatViewController, top.isOpenedForBench {
                    chat = top
                    break
                }
            }
            guard let chat else {
                MidgarLog.info("bench live: chat never opened", category: .performance)
                return
            }
            let collection = census(of: chat.view).compactMap { $0.view as? UICollectionView }.first
            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_OPENBRAIN"] != nil {
                chat.openLatestBrainForBench()
            }
            reset()
            await probeResume(chat: nil, collection: collection, in: chat.view.window)
            MidgarLog.info("bench open done live", category: .performance)
        }

        private func run() async {
            try? await Task.sleep(for: .seconds(4))
            guard let stack else {
                MidgarLog.info("bench open: no stack", category: .performance)
                return
            }
            watchRunLoop()
            let script = Self.script(turns: turns)
            let session = AgentSession(
                id: "bench-open", agentType: .claudeCode, title: "Bench long conversation",
                directory: "/Users/demo/dev/bench", createdAt: Date(), updatedAt: Date(),
                model: "claude-fable-5")
            let sends = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"] == "send"
            let backend = MockBackend(
                agentType: .claudeCode, scripts: [session.id: script],
                replyTurns: sends ? [Self.script(turns: 1)] : [], interactive: sends,
                sessions: [session])
            var leakedViews = 0
            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"] == "plainpush" {
                let root = UIViewController()
                root.view.backgroundColor = .systemBackground
                root.title = "Root"
                let plain = UINavigationController(rootViewController: root)
                plain.navigationBar.prefersLargeTitles = true
                window.rootViewController?.present(plain, animated: false)
                try? await Task.sleep(for: .seconds(1))
                for cycle in 1...cycles {
                    let empty = UIViewController()
                    empty.view.backgroundColor = .systemBackground
                    empty.title = "Pushed"
                    reset()
                    plain.pushViewController(empty, animated: true)
                    try? await Task.sleep(for: .seconds(1))
                    MidgarLog.info(
                        "bench plainpush cycle=\(cycle) \(snapshot())", category: .performance)
                    plain.popViewController(animated: false)
                    try? await Task.sleep(for: .seconds(0.5))
                }
                MidgarLog.info(
                    "bench open done turns=\(turns) cycles=\(cycles)", category: .performance)
                return
            }
            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"] == "emptypush" {
                for cycle in 1...cycles {
                    let empty = UIViewController()
                    empty.view.backgroundColor = .systemBackground
                    reset()
                    stack.pushViewController(empty, animated: true)
                    try? await Task.sleep(for: .seconds(1))
                    MidgarLog.info(
                        "bench emptypush cycle=\(cycle) \(snapshot())", category: .performance)
                    stack.popViewController(animated: false)
                    try? await Task.sleep(for: .seconds(0.5))
                }
                MidgarLog.info(
                    "bench open done turns=\(turns) cycles=\(cycles)", category: .performance)
                return
            }
            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"] == "resize" {
                await resizeWalk(backend: backend, session: session)
                MidgarLog.info(
                    "bench open done turns=\(turns) cycles=\(cycles)", category: .performance)
                return
            }
            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"] == "double" {
                await doublePush(backend: backend, session: session, in: stack)
                MidgarLog.info(
                    "bench open done turns=\(turns) cycles=\(cycles)", category: .performance)
                return
            }
            let rest = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_REST"].flatMap(Double.init) ?? 1
            for cycle in 1...cycles {
                let trip = await trip(cycle: cycle, backend: backend, session: session, in: stack)
                try? await Task.sleep(for: .seconds(1.5 * rest))
                let left = survivors(of: trip.tree, chat: trip.chat)
                leakedViews = max(leakedViews, trip.tree.filter { $0.view != nil }.count)
                MidgarLog.info(
                    "bench open cycle=\(cycle) turns=\(turns) \(trip.report) afterPop[\(left)] footprintMB=\(footprintMegabytes())",
                    category: .performance
                )
                try? await Task.sleep(for: .seconds(rest))
            }
            let beforeWarning = footprintMegabytes()
            NotificationCenter.default.post(
                name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared)
            try? await Task.sleep(for: .seconds(0.5))
            MidgarLog.info(
                "bench memorywarning footprintMB before=\(beforeWarning) after=\(footprintMegabytes())", category: .performance)
            MidgarLog.info(
                leakedViews == 0
                    ? "CHAT_LIFETIME_OK every popped chat released its views"
                    : "CHAT_LIFETIME_FAIL a popped chat left \(leakedViews) views alive", category: .performance)
            MidgarLog.info(
                "bench open done turns=\(turns) cycles=\(cycles)", category: .performance)
        }

        private struct Trip {
            let report: String
            let tree: [WeakView]
            let chat: WeakChat
        }

        private func doublePush(
            backend: MockBackend, session: AgentSession, in stack: UINavigationController
        ) async {
            let base = stack.viewControllers.count
            MidgarLog.info("bench double start depth=\(base)", category: .performance)
            let other = AgentSession(
                id: "bench-other", agentType: .claudeCode, title: "Bench other conversation",
                directory: "/Users/demo/dev/bench", createdAt: Date(), updatedAt: Date(),
                model: "claude-fable-5")
            let third = AgentSession(
                id: "bench-third", agentType: .claudeCode, title: "Bench third conversation",
                directory: "/Users/demo/dev/bench", createdAt: Date(), updatedAt: Date(),
                model: "claude-fable-5")
            let both = MockBackend(
                agentType: .claudeCode,
                scripts: [
                    session.id: Self.script(turns: turns), other.id: Self.script(turns: 4),
                    third.id: Self.script(turns: 4),
                ],
                sessions: [session, other, third])
            let make = { (target: AgentSession) in
                ChatViewController(
                    viewModel: ChatViewModel(
                        backend: both, session: target, contextID: DemoWorld.claudeProfile.id,
                        serverName: "bench"))
            }
            let unguarded = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_NOGUARD"] != nil
            let push = { (chat: ChatViewController) in
                if unguarded {
                    stack.pushViewController(chat, animated: true)
                } else {
                    ChatNavigator.shared.push(chat, on: stack, animated: true)
                }
            }

            push(make(session))
            try? await Task.sleep(for: .milliseconds(80))
            push(make(session))
            try? await Task.sleep(for: .seconds(2.5))
            report("same chat twice", expect: base + 1, stack: stack)

            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_ROTATE"] != nil {
                push(make(other))
                try? await Task.sleep(for: .milliseconds(120))
                turn(to: .landscapeRight)
                try? await Task.sleep(for: .seconds(2.5))
                report("a rotation during the push", expect: base + 2, stack: stack)
                turn(to: .portrait)
                try? await Task.sleep(for: .seconds(1.5))
                stack.popViewController(animated: false)
            }

            push(make(other))
            try? await Task.sleep(for: .milliseconds(80))
            push(make(session))
            try? await Task.sleep(for: .seconds(2.5))
            report("another chat during the push", expect: base + 3, stack: stack)

            stack.popViewController(animated: true)
            try? await Task.sleep(for: .milliseconds(80))
            push(make(third))
            try? await Task.sleep(for: .seconds(2.5))
            report("a push during a pop", expect: base + 3, stack: stack)

            MidgarLog.info("bench swipe wait cycle=1", category: .performance)
            let started = CFAbsoluteTimeGetCurrent()
            let depth = stack.viewControllers.count
            for _ in 0..<500 {
                try? await Task.sleep(for: .milliseconds(10))
                if stack.viewControllers.count < depth, stack.transitionCoordinator == nil { break }
            }
            MidgarLog.info(
                "bench double swipe depth=\(depth)->\(stack.viewControllers.count) after \(Int((CFAbsoluteTimeGetCurrent() - started) * 1000))ms gesture[\(popGestureReading(of: stack))]",
                category: .performance
            )
            stack.popToRootViewController(animated: false)
        }

        private func turn(to mask: UIInterfaceOrientationMask) {
            window.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
                MidgarLog.info("bench rotate refused \(error)", category: .performance)
            }
        }

        private func report(_ name: String, expect depth: Int, stack: UINavigationController) {
            let got = stack.viewControllers.count
            MidgarLog.info(
                "\(got == depth ? "NAV_GUARD_OK" : "NAV_GUARD_FAIL") \(name) depth=\(got) expected=\(depth) gesture[\(popGestureReading(of: stack))] transition=\(stack.transitionCoordinator != nil)",
                category: .performance
            )
        }

        /// `TAILSCODE_BENCH_SCENARIO=resize` opens the long chat in the workspace and walks the window
        /// through the widths a split gives an iPad mini, sideways and upright, timing the layout
        /// pass at each size and the longest stall in the seconds after it. iPadOS shows the last
        /// frame stretched into the new tile until the app draws again, so this is how long a split
        /// looks crushed.
        private func resizeWalk(backend: MockBackend, session: AgentSession) async {
            guard let workspace = window.rootViewController as? WorkspaceSplitViewController else { return }
            let model = ChatViewModel(
                backend: backend, session: session, contextID: DemoWorld.claudeProfile.id,
                serverName: "bench")
            let chat = ChatViewController(viewModel: model)
            workspace.showConversation(chat, animated: false)
            await untilOpened(chat)
            try? await Task.sleep(for: .seconds(3))
            let screen = window.windowScene?.screen.bounds ?? window.bounds
            let sizes: [CGSize] = [
                CGSize(width: 1158, height: 756), CGSize(width: 773, height: 756),
                CGSize(width: 575, height: 756), CGSize(width: 368, height: 756),
                CGSize(width: 1158, height: 756), CGSize(width: 756, height: 1158),
                CGSize(width: 375, height: 1158), CGSize(width: 756, height: 1158),
            ]
            for size in sizes {
                reset()
                let started = CACurrentMediaTime()
                workspace.traitOverrides.horizontalSizeClass = size.width < 680 ? .compact : .regular
                window.bounds = CGRect(origin: .zero, size: size)
                window.center = CGPoint(x: screen.midX, y: screen.midY)
                window.transform = size.width > screen.width ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
                window.layoutIfNeeded()
                let laid = (CACurrentMediaTime() - started) * 1000
                try? await Task.sleep(for: .seconds(1.5))
                MidgarLog.info(
                    "bench resize to \(Int(size.width))x\(Int(size.height)) layoutMs=\(Int(laid)) rows=\(chat.providedItems.count) \(snapshot())",
                    category: .performance)
            }
        }

        private func trip(
            cycle: Int, backend: MockBackend, session: AgentSession, in stack: UINavigationController
        ) async -> Trip {
            let pressed = CACurrentMediaTime()
            let model = ChatViewModel(
                backend: backend, session: session, contextID: DemoWorld.claudeProfile.id,
                serverName: "bench")
            let chat = ChatViewController(viewModel: model)
            chat.timeline.begin(at: pressed)
            chat.timeline.mark("made")
            reset()
            ChatNavigator.shared.push(chat, on: stack, animated: true)
            await untilOpened(chat)
            let opened = snapshot()
            await untilAppeared(chat, in: stack)
            let pushed = snapshot()
            MidgarLog.info(
                "bench cells provided=\(chat.providedItems.count) items=\(chat.providedItems.prefix(40).map(String.init).joined(separator: ","))", category: .performance)
            reset()
            let settle = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SETTLE"].flatMap(Double.init) ?? 2
            try? await Task.sleep(for: .seconds(settle))
            let settled = snapshot()
            let tree = census(of: chat.view)
            MidgarLog.info("bench chrome \(chromeCensus(of: chat.view))", category: .performance)
            if let under = stack.viewControllers.dropLast().last?.viewIfLoaded {
                MidgarLog.info("bench under \(weight(of: under))", category: .performance)
            }
            let endGap = tree.compactMap { $0.view as? UICollectionView }.first.map {
                Int($0.contentSize.height + $0.adjustedContentInset.bottom - $0.bounds.height - $0.contentOffset.y)
            }
            MidgarLog.info(
                "bench end gap=\(endGap.map(String.init) ?? "-")pt", category: .performance)
            await stage(scenario: ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"], chat: chat, tree: tree)
            let rootAddress = String(describing: Unmanaged.passUnretained(chat.view).toOpaque())
            let collection = tree.compactMap { $0.view as? UICollectionView }.first
            let collectionAddress = collection.map {
                String(describing: Unmanaged.passUnretained($0).toOpaque())
            }
            MidgarLog.info(
                "bench addresses cycle=\(cycle) root=\(rootAddress) collection=\(collectionAddress ?? "-")", category: .performance)
            let gesture = popGestureReading(of: stack)
            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"] == "resume" {
                if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_OPENBRAIN"] != nil {
                    chat.openLatestBrainForBench()
                    try? await Task.sleep(for: .seconds(1))
                }
                if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_KEYBOARD"] != nil {
                    tree.compactMap { $0.view as? UITextView }.last?.becomeFirstResponder()
                    try? await Task.sleep(for: .seconds(1))
                }
                await probeResume(chat: chat, collection: collection, in: chat.view.window)
            }
            reset()
            let swiped = await awaitSwipe(cycle: cycle, chat: chat, in: stack)
            if stack.topViewController === chat {
                stack.popViewController(animated: true)
                await untilGone(chat, in: stack)
            }
            let popped = snapshot()
            var brainViews: [String: Int] = [:]
            for item in tree where item.name.contains("Brain") || item.name.contains("Neural") {
                brainViews[item.name, default: 0] += 1
            }
            let heads = brainViews.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
            return Trip(
                report:
                    "open[\(opened)] push[\(pushed)] settled[\(settled)] pop[\(popped)] gesture[\(gesture)] swipe[\(swiped)] brain[\(heads)]",
                tree: tree, chat: WeakChat(value: chat))
        }

        private func watchRunLoop() {
            let observer = CFRunLoopObserverCreateWithHandler(
                nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue,
                true, 3_000_000
            ) { [weak self] _, activity in
                MainActor.assumeIsolated { self?.noteTurn(activity) }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            self.observer = observer
        }

        private func noteTurn(_ activity: CFRunLoopActivity) {
            let now = CFAbsoluteTimeGetCurrent()
            if activity == .afterWaiting {
                turnStart = now
                turnCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                return
            }
            guard turnStart > 0 else { return }
            let elapsed = (now - turnStart) * 1000
            let cpu = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - turnCPU) / 1_000_000
            if elapsed > 100 {
                MidgarLog.info(
                    "bench long turn t=\(Int(Date().timeIntervalSince1970 * 1000)) wall=\(Int(elapsed))ms cpu=\(Int(cpu))ms app=\(UIApplication.shared.applicationState.rawValue)", category: .performance)
            }
            if cpu > 6 { bigTurns.append(Int(cpu)) }
            longestCPU = max(longestCPU, cpu)
            cpuTotal += cpu
            turnStart = 0
            longest = max(longest, elapsed)
            busyTotal += elapsed
            if elapsed > 17 {
                slowTotal += elapsed
                slowCount += 1
            }
        }

        private func footprintMegabytes() -> Int {
            MemoryWatch.footprintMegabytes()
        }

        private func reset() {
            busyTotal = 0
            windowStart = CFAbsoluteTimeGetCurrent()
            longest = 0
            longestCPU = 0
            cpuTotal = 0
            bigTurns = []
            slowTotal = 0
            slowCount = 0
        }

        private func snapshot() -> String {
            "fits=\(TextBubbleCell.fitCount) verified=\(TextBubbleCell.verifiedFits) cpuLongest=\(Int(longestCPU))ms cpuTotal=\(Int(cpuTotal))ms turns>6ms=\(bigTurns.map(String.init).joined(separator: "/")) longest=\(Int(longest))ms slowTurns=\(slowCount) slowTotal=\(Int(slowTotal))ms busy=\(Int(busyTotal))/\(Int((CFAbsoluteTimeGetCurrent() - windowStart) * 1000))ms window=\(Int((CFAbsoluteTimeGetCurrent() - windowStart) * 1000))ms"
        }

        private func stage(scenario: String?, chat: ChatViewController, tree: [WeakView]) async {
            switch scenario {
            case "keyboard":
                let field = tree.compactMap { $0.view as? UITextView }.last
                field?.becomeFirstResponder()
                try? await Task.sleep(for: .seconds(1))
            case "send":
                reset()
                chat.composerDidSend("A question asked at the end of a long conversation, to time the send.")
                try? await Task.sleep(for: .milliseconds(700))
                MidgarLog.info("bench send rise \(snapshot())", category: .performance)
                reset()
                try? await Task.sleep(for: .seconds(3))
                MidgarLog.info("bench send answer \(snapshot())", category: .performance)
            default:
                break
            }
        }

        private func awaitSwipe(
            cycle: Int, chat: ChatViewController, in stack: UINavigationController
        ) async -> String {
            guard ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SWIPE"] != nil else {
                return "off"
            }
            MidgarLog.info("bench swipe wait cycle=\(cycle)", category: .performance)
            let started = CFAbsoluteTimeGetCurrent()
            for _ in 0..<600 {
                try? await Task.sleep(for: .milliseconds(10))
                if stack.topViewController !== chat, stack.transitionCoordinator == nil {
                    return "popped after \(Int((CFAbsoluteTimeGetCurrent() - started) * 1000))ms"
                }
            }
            return "stayed"
        }

        /// Writes what the transcript's scroll view and every recogniser around it say, whenever any
        /// of it changes, for as long as `TAILSCODE_BENCH_PROBE` seconds (default 60): the reading
        /// to put beside a real swipe sent to the app after it came back from the background.
        private func probeResume(
            chat: ChatViewController?, collection: UICollectionView?, in window: UIWindow?
        ) async {
            guard let collection else { return }
            let seconds = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_PROBE"].flatMap(Double.init) ?? 60
            var last = ""
            var scrollingDown = true
            var nextScroll = CFAbsoluteTimeGetCurrent()
            ScrollDrive.isDriving = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCROLL"] != nil
            defer {
                ScrollDrive.isDriving = false
                (collection.delegate as? ChatViewController)?.releaseScrollHold()
            }
            let deadline = CFAbsoluteTimeGetCurrent() + seconds
            MidgarLog.info(
                "bench resume probe start footprintMB=\(footprintMegabytes()) rows=\(Int(collection.contentSize.height))pt", category: .performance)
            var lastCPU = processCPUSeconds()
            var lastCPUAt = CFAbsoluteTimeGetCurrent()
            let flag = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("warn")
            while CFAbsoluteTimeGetCurrent() < deadline {
                if FileManager.default.fileExists(atPath: flag.path) {
                    try? FileManager.default.removeItem(at: flag)
                    NotificationCenter.default.post(
                        name: UIApplication.didReceiveMemoryWarningNotification,
                        object: UIApplication.shared)
                    MidgarLog.info(
                        "bench resume memory warning posted footprintMB=\(footprintMegabytes())", category: .performance)
                }
                let snap = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("snap")
                if FileManager.default.fileExists(atPath: snap.path) {
                    try? FileManager.default.removeItem(at: snap)
                    MidgarLog.info("bench resume turns[\(snapshot())]", category: .performance)
                    reset()
                }
                let refetch = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("refetch")
                if FileManager.default.fileExists(atPath: refetch.path), let chat {
                    try? FileManager.default.removeItem(at: refetch)
                    let fresh =
                        Self.transcriptMessages()
                        ?? ChatRebuildBench.conversation(turns: turns, growing: "Done.")
                    let before = footprintMegabytes()
                    let spent = chat.renderRefetchedCopyForBench(fresh)
                    MidgarLog.info(
                        "bench resume refetched \(fresh.count) messages rendered in \(Int(spent)) ms footprintMB \(before)->\(footprintMegabytes())", category: .performance)
                }
                if CFAbsoluteTimeGetCurrent() - lastCPUAt >= 1 {
                    let now = processCPUSeconds()
                    let wall = CFAbsoluteTimeGetCurrent() - lastCPUAt
                    MidgarLog.info(
                        "bench resume cpu=\(Int((now - lastCPU) / wall * 100))% app=\(UIApplication.shared.applicationState.rawValue) footprintMB=\(footprintMegabytes())", category: .performance)
                    lastCPU = now
                    lastCPUAt = CFAbsoluteTimeGetCurrent()
                }
                if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCROLL"] != nil,
                    CFAbsoluteTimeGetCurrent() >= nextScroll
                {
                    nextScroll = CFAbsoluteTimeGetCurrent() + 0.7
                    let page = collection.bounds.height
                    let limit = max(0, collection.contentSize.height - page)
                    var target =
                        collection.contentOffset.y + (scrollingDown ? page * 0.55 : -page * 0.55)
                    if target >= limit {
                        target = limit
                        scrollingDown = false
                    }
                    if target <= 0 {
                        target = 0
                        scrollingDown = true
                    }
                    collection.setContentOffset(
                        CGPoint(x: collection.contentOffset.x, y: target), animated: true)
                    MidgarLog.info(
                        "bench scroll to=\(Int(target)) limit=\(Int(limit))", category: .performance)
                }
                let reading = resumeReading(of: collection, in: window)
                if reading != last || !reading.contains("tracking=false dragging=false decelerating=false") {
                    last = reading
                    MidgarLog.info(
                        "bench resume t=\(Int(Date().timeIntervalSince1970 * 1000)) \(reading)",
                        category: .performance
                    )
                }
                try? await Task.sleep(for: .milliseconds(40))
            }
            MidgarLog.info(
                "bench resume probe end lastText=\(chat?.lastTextLengthForBench ?? -2)", category: .performance)
        }

        private func processCPUSeconds() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
            let system = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
            return user + system
        }

        private func resumeReading(of collection: UICollectionView, in window: UIWindow?) -> String {
            let state: String
            switch UIApplication.shared.applicationState {
            case .active: state = "active"
            case .inactive: state = "inactive"
            default: state = "background"
            }
            var busy: [String] = []
            var view: UIView? = collection
            while let current = view {
                for recognizer in current.gestureRecognizers ?? [] where recognizer.state != .possible {
                    busy.append("\(type(of: recognizer))@\(type(of: current))=\(recognizer.state.rawValue)")
                }
                view = current.superview
            }
            let pan = collection.panGestureRecognizer
            return
                "app=\(state) y=\(Int(collection.contentOffset.y)) tracking=\(collection.isTracking) dragging=\(collection.isDragging) decelerating=\(collection.isDecelerating) pan=\(pan.state.rawValue) panEnabled=\(pan.isEnabled) scrollEnabled=\(collection.isScrollEnabled) interaction=\(collection.isUserInteractionEnabled) busy[\(busy.joined(separator: ","))] size=\(Int(collection.contentSize.height)) inset=\(Int(collection.contentInset.top))/\(Int(collection.contentInset.bottom))"
        }

        private func untilOpened(_ chat: ChatViewController) async {
            for _ in 0..<600 {
                try? await Task.sleep(for: .milliseconds(5))
                if chat.isOpenedForBench { return }
            }
        }

        private func untilAppeared(_ chat: ChatViewController, in stack: UINavigationController) async {
            for _ in 0..<400 {
                try? await Task.sleep(for: .milliseconds(10))
                if stack.topViewController === chat, stack.transitionCoordinator == nil,
                    chat.isViewLoaded, chat.view.window != nil
                {
                    return
                }
            }
        }

        private func untilGone(_ chat: ChatViewController, in stack: UINavigationController) async {
            for _ in 0..<400 {
                try? await Task.sleep(for: .milliseconds(10))
                if stack.topViewController !== chat, stack.transitionCoordinator == nil { return }
            }
        }

        private func popGestureReading(of stack: UINavigationController) -> String {
            guard let pop = stack.interactivePopGestureRecognizer else { return "none" }
            let begins = pop.delegate?.gestureRecognizerShouldBegin?(pop) ?? true
            return
                "enabled=\(pop.isEnabled) state=\(pop.state.rawValue) shouldBegin=\(begins) depth=\(stack.viewControllers.count) transition=\(stack.transitionCoordinator != nil)"
        }

        /// An answer of that many words in paragraphs of forty, the way a model writes one, so a
        /// streamed token is measured against a row the size of a paragraph and not against one
        /// ever-growing block of text.
        private static func answer(words: Int) -> String {
            var paragraphs: [String] = []
            var remaining = words
            while remaining > 0 {
                let take = min(remaining, 40)
                paragraphs.append(String(repeating: "streaming word ", count: take))
                remaining -= take
            }
            return paragraphs.joined(separator: "\n\n")
        }

        /// A cached transcript from a real conversation, named by `TAILSCODE_BENCH_TRANSCRIPT`, in
        /// place of the generated one: the size of a chat somebody actually has.
        private static func transcriptMessages() -> [ChatMessage]? {
            guard let path = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_TRANSCRIPT"],
                let data = try? Data(contentsOf: URL(fileURLWithPath: path))
            else { return nil }
            return try? JSONDecoder().decode([ChatMessage].self, from: data)
        }

        private static func script(turns: Int) -> [MockScriptStep] {
            let messages =
                transcriptMessages() ?? ChatRebuildBench.conversation(turns: turns, growing: "Done.")
            let steps = messages.map {
                MockScriptStep(.messageUpserted($0, replaceParts: true), delay: .milliseconds(0))
            }
            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"] == "tokens"
                || ProcessInfo.processInfo.environment["TAILSCODE_BENCH_GROW"] != nil,
                let last = messages.last
            {
                var growing = steps
                for index in 1...300 {
                    var grown = last
                    grown.parts = [
                        MessagePart(id: "a", kind: .text(Self.answer(words: index)))
                    ]
                    growing.append(
                        MockScriptStep(
                            .messageUpserted(grown, replaceParts: true), delay: .milliseconds(30)))
                }
                return growing + [MockScriptStep(.status(.idle), delay: .milliseconds(0))]
            }
            if ProcessInfo.processInfo.environment["TAILSCODE_BENCH_SCENARIO"] == "stream"
                || ProcessInfo.processInfo.environment["TAILSCODE_BENCH_STREAM"] != nil
            {
                return steps + [
                    MockScriptStep(.status(.running), delay: .milliseconds(0)),
                    MockScriptStep(.status(.running), delay: .seconds(600)),
                ]
            }
            return steps + [MockScriptStep(.status(.idle), delay: .milliseconds(0))]
        }
    }
#endif
