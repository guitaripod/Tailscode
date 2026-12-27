#if DEBUG
    import MidgarCore
    import QuartzCore
    import UIKit

    /// Whether a list keeps the display's full pace while it moves, measured on the device:
    /// `TAILSCODE_SCROLL_BENCH=<chat|home|list|sheet>:<passes>:<points a second>` scrolls the chat a
    /// `TAILSCODE_OPEN_SESSION` launch opened (`chat`), Home's board (`home`), the chat list
    /// beside a conversation (`list`, the iPad's and a phone held sideways) or the account of a
    /// Ironwit in its sheet (`sheet`, opened by a `TAILSCODE_NEURAL_WALK` `sheet` step) from top
    /// to bottom and back, `passes` times, a display frame at a time the way a finger moves it,
    /// asking the display for 120 Hz. A fourth field, `here`, starts where the list stands and
    /// heads up first, which is how a list opened at its end is read. A speed of 0 leaves the list where
    /// it is with no finger on it and counts the frames for ten seconds a pass, which is a page
    /// watched while its chats work. The list is told a drag began
    /// and ended, so a page that follows its end lets go of it as it does for a finger. Every pass writes one
    /// `SCROLL_BENCH` line: frames shown, the frames the display had to repeat because the main
    /// thread was late (`late`), the worst wait, the 50th, 95th and 99th percentile frame times,
    /// and how often what was on screen moved by anything but the scroll (`jumps`, with the worst
    /// in points: a row that was measured late and pushed the rows under the finger), each named on a
    /// `SCROLL_JUMP` line. `busy` is what the main thread spent on each frame from its tick until its
    /// drawing was handed over, layout, text and commit together, and `main` the share of the pass that
    /// thread was at work at all; what the GPU then makes of it is on no line here and is read with
    /// `pymobiledevice3 developer dvt graphics`. A late frame is told to `MainSampler`, which says what
    /// held it, and stands on a `SCROLL_LATE` line by the clock the rest of the log is written on. A
    /// `SCROLL_COST` line beside it prices the parts that were timed (`ScrollCost`), and the run
    /// ends with the same over every pass.
    @MainActor
    final class ScrollBench: NSObject {
        enum Target: String {
            case chat
            case home
            case list
            case sheet
        }

        private static var running: ScrollBench?

        static var target: Target? {
            ProcessInfo.processInfo.environment["TAILSCODE_SCROLL_BENCH"]
                .flatMap { $0.split(separator: ":").first.map(String.init) }
                .flatMap(Target.init(rawValue:))
        }

        /// Starts the run on `view` once, when the launch asked for `target`.
        static func startIfAsked(_ target: Target, on view: UIScrollView) {
            guard running == nil, Self.target == target,
                let raw = ProcessInfo.processInfo.environment["TAILSCODE_SCROLL_BENCH"]
            else { return }
            let parts = raw.split(separator: ":").map(String.init)
            let passes = parts.count > 1 ? Int(parts[1]) ?? 4 : 4
            let speed = parts.count > 2 ? Double(parts[2]) ?? 2400 : 2400
            let bench = ScrollBench(view: view, target: target, passes: passes, speed: speed)
            bench.startsHere = parts.count > 3 && parts[3] == "here"
            running = bench
            bench.keepScreenLit()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                await bench.waitForThePage()
                bench.begin()
            }
        }

        /// A phone nobody touches turns its screen off in the middle of a run, and the wait until it is
        /// lit reads as the latest frame of all. Home's Colosseum lets the screen go as it closes, a
        /// moment after a run began, so every pass asks again.
        private func keepScreenLit() { UIApplication.shared.isIdleTimerDisabled = true }

        /// A long chat with no saved copy on the phone is read off its server first, which can take
        /// longer than the wait before a run, and a run over an empty page measures nothing. A run
        /// that moves nothing counts the frames of a short page as well as those of a long one.
        private func waitForThePage() async {
            for _ in 0..<40 where !stands {
                guard let view, view.contentSize.height <= view.bounds.height else { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }

        private weak var view: UIScrollView?
        private let target: Target
        private let passes: Int
        private let speed: CGFloat
        /// Whether this run only watches the frames of a list nobody moves.
        private var stands: Bool { speed == 0 }
        private var stood: Double = 0
        /// The frames a run lets go by before it counts any. It opens by putting the page at its
        /// first row, a screenful of rows made in one frame, which no finger asks for.
        private static let settling = 12
        private var settled = 0
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0
        private var headingDown = true
        private var startsHere = false
        private var pass = 1
        private var waits: [Double] = []
        private var all: [Double] = []
        private var late = 0
        private var lateAll = 0
        private var lateFrames: [(at: Date, wait: Double)] = []
        private var expected: Double = 1.0 / 120
        private weak var tracked: UIView?
        private var trackedAt: CGFloat = 0
        private var trackedPath: IndexPath?
        private var jumps = 0
        private var jumpsAll = 0
        private var worstJump: CGFloat = 0
        private var worstJumpAll: CGFloat = 0
        private var ticked: CFTimeInterval = 0
        private var busy: [Double] = []
        private var busyAll: [Double] = []
        private var worked: UInt64 = 0
        private var workedAll: Double = 0
        private var handOver: CFRunLoopObserver?

        private init(view: UIScrollView, target: Target, passes: Int, speed: Double) {
            self.view = view
            self.target = target
            self.passes = passes
            self.speed = CGFloat(speed)
        }

        private func begin() {
            guard let view else { return }
            ScrollDrive.isDriving = !stands
            ScrollCost.isOn = true
            NeuralHeadView.costProbe = { name, spent in ScrollCost.note(name, spent) }
            let inset = view.adjustedContentInset
            if !stands { view.delegate?.scrollViewWillBeginDragging?(view) }
            if startsHere || stands {
                headingDown = false
            } else {
                view.setContentOffset(CGPoint(x: view.contentOffset.x, y: -inset.top), animated: false)
            }
            let link = CADisplayLink(target: self, selector: #selector(step))
            link.preferredFrameRateRange = MidgarFrameRate.motion.range()
            link.add(to: .main, forMode: .common)
            self.link = link
            watchHandOver()
            MidgarLog.notice(
                "SCROLL_BENCH start \(target.rawValue) passes=\(passes) speed=\(Int(speed)) height=\(Int(view.contentSize.height)) max=\(view.window?.screen.maximumFramesPerSecond ?? 0)",
                category: .performance)
        }

        /// Core Animation hands a frame over as the run loop goes to sleep, at order 2,000,000, so an
        /// observer right behind it is told when everything the frame asked of this thread is done.
        private func watchHandOver() {
            worked = Self.threadTime
            let observer = CFRunLoopObserverCreateWithHandler(
                nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 2_000_001
            ) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.noteHandOver() }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            handOver = observer
        }

        private func noteHandOver() {
            guard ticked > 0 else { return }
            busy.append(CACurrentMediaTime() - ticked)
            ticked = 0
        }

        /// How long the main thread has run in its life, in nanoseconds.
        private static var threadTime: UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

        @objc private func step(_ link: CADisplayLink) {
            guard let view else { return finish() }
            guard settled >= Self.settling else { return settle(at: link.timestamp) }
            ticked = CACurrentMediaTime()
            let now = link.timestamp
            expected = link.targetTimestamp - link.timestamp
            let wait = last == 0 ? expected : now - last
            last = now
            waits.append(wait)
            if wait > expected * 1.5 {
                late += Int((wait / expected).rounded()) - 1
                lateFrames.append((Date(timeIntervalSinceNow: now - CACurrentMediaTime()), wait))
                MainSampler.shared?.report("scroll late \(Int(wait * 1000)) ms", since: now - wait)
            }
            if stands {
                stood += wait
                guard stood >= 10 else { return }
                stood = 0
                endPass()
                if pass > passes { finish() }
                return
            }
            noteJump(in: view)
            let inset = view.adjustedContentInset
            let floor = -inset.top
            let ceiling = max(floor, view.contentSize.height + inset.bottom - view.bounds.height)
            var y = view.contentOffset.y + speed * CGFloat(wait) * (headingDown ? 1 : -1)
            if y >= ceiling {
                y = ceiling
                headingDown = false
            } else if y <= floor {
                y = floor
                headingDown = true
                endPass()
                if pass > passes { return finish() }
            }
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: y), animated: false)
            track(in: view, at: y)
        }

        private func settle(at now: CFTimeInterval) {
            settled += 1
            last = now
            worked = Self.threadTime
            _ = ScrollCost.drain()
        }

        /// Whether the row followed since the last frame stands where the scroll alone would have
        /// put it, now that the frame between has been laid out.
        private func noteJump(in view: UIScrollView) {
            guard let tracked, tracked.superview != nil, tracked.window != nil, path(of: tracked, in: view) == trackedPath
            else { return }
            let moved = tracked.frame.minY - view.contentOffset.y - trackedAt
            guard abs(moved) > 0.75 else { return }
            jumps += 1
            worstJump = max(worstJump, abs(moved))
            MidgarLog.notice(
                "SCROLL_JUMP \(target.rawValue) pass=\(pass) \(type(of: tracked)) at=\(trackedPath?.item ?? -1) by=\(Int(moved.rounded()))",
                category: .performance)
        }

        /// A cell that left the screen is worn again by another row, which stands where that row does
        /// and is no jump of the one followed.
        private func path(of cell: UIView, in view: UIScrollView) -> IndexPath? {
            (cell as? UICollectionViewCell).flatMap { (view as? UICollectionView)?.indexPath(for: $0) }
        }

        /// Follows the row nearest the middle of the window, which is the one a reader's eye is on,
        /// and notes where the offset just set puts it.
        private func track(in view: UIScrollView, at y: CGFloat) {
            guard let collection = view as? UICollectionView else { return }
            let middle = y + view.bounds.height / 2
            if let held = tracked, held.superview != nil, held.frame.minY <= middle, held.frame.maxY >= middle,
                path(of: held, in: view) == trackedPath
            {
                trackedAt = held.frame.minY - y
                return
            }
            let next = collection.visibleCells.first { $0.frame.minY <= middle && $0.frame.maxY >= middle }
            tracked = next
            trackedPath = next.flatMap { collection.indexPath(for: $0) }
            trackedAt = (next?.frame.minY ?? 0) - y
        }

        private func endPass() {
            let spent = Double(Self.threadTime - worked) / 1e9
            MidgarLog.notice(
                "SCROLL_BENCH \(target.rawValue) pass=\(pass) \(Self.summary(waits, late: late, frame: expected)) \(Self.work(busy, spent: spent, over: waits)) jumps=\(jumps) worstJump=\(Int(worstJump.rounded()))",
                category: .performance)
            MidgarLog.notice("SCROLL_COST \(target.rawValue) pass=\(pass) \(ScrollCost.drain())", category: .performance)
            if !lateFrames.isEmpty {
                let told = lateFrames.map {
                    "\($0.at.formatted(.iso8601.time(includingFractionalSeconds: true))) \(Int($0.wait * 1000)) ms"
                }
                MidgarLog.notice(
                    "SCROLL_LATE \(target.rawValue) pass=\(pass) \(told.joined(separator: ", "))", category: .performance)
                lateFrames = []
            }
            all += waits
            lateAll += late
            jumpsAll += jumps
            worstJumpAll = max(worstJumpAll, worstJump)
            busyAll += busy
            workedAll += spent
            waits = []
            busy = []
            late = 0
            jumps = 0
            worstJump = 0
            pass += 1
            keepScreenLit()
            worked = Self.threadTime
        }

        private func finish() {
            link?.invalidate()
            link = nil
            if let handOver { CFRunLoopObserverInvalidate(handOver) }
            handOver = nil
            ScrollDrive.isDriving = false
            UIApplication.shared.isIdleTimerDisabled = false
            if let view { view.delegate?.scrollViewDidEndDragging?(view, willDecelerate: false) }
            ScrollCost.isOn = false
            NeuralHeadView.costProbe = nil
            MidgarLog.notice(
                "SCROLL_BENCH \(target.rawValue) total \(Self.summary(all, late: lateAll, frame: expected)) \(Self.work(busyAll, spent: workedAll, over: all)) jumps=\(jumpsAll) worstJump=\(Int(worstJumpAll.rounded()))",
                category: .performance)
            MidgarLog.flush()
            Self.running = nil
        }

        private static func work(_ busy: [Double], spent: Double, over waits: [Double]) -> String {
            guard !busy.isEmpty else { return "busy=-" }
            let sorted = busy.sorted()
            func at(_ q: Double) -> String {
                String(format: "%.2f", sorted[min(sorted.count - 1, Int(Double(sorted.count) * q))] * 1000)
            }
            let share = spent / max(waits.reduce(0, +), 0.001) * 100
            return
                "busy p50=\(at(0.5)) p95=\(at(0.95)) p99=\(at(0.99)) max=\(at(1)) main=\(String(format: "%.1f", share))%"
        }

        private static func summary(_ waits: [Double], late: Int, frame: Double) -> String {
            guard !waits.isEmpty else { return "frames=0" }
            let sorted = waits.sorted()
            func at(_ q: Double) -> String {
                String(format: "%.1f", sorted[min(sorted.count - 1, Int(Double(sorted.count) * q))] * 1000)
            }
            let seconds = waits.reduce(0, +)
            let fps = Double(waits.count) / max(seconds, 0.001)
            return
                "frames=\(waits.count) fps=\(Int(fps.rounded())) late=\(late) worst=\(String(format: "%.1f", (sorted.last ?? 0) * 1000))ms p50=\(at(0.5)) p95=\(at(0.95)) p99=\(at(0.99)) frame=\(String(format: "%.1f", frame * 1000))"
        }
    }
#endif

/// What the parts of a row cost the main thread while a list is being scrolled by the bench:
/// `ScrollCost.time("account.said.configure") { … }` adds the time the work took under that name,
/// and every pass of the bench writes one `SCROLL_COST` line with each name's calls, total and
/// worst. Outside a bench run, and in a release build, it is the work and nothing else.
@MainActor
enum ScrollCost {
    #if DEBUG
        private static var table: [String: (calls: Int, total: Double, worst: Double)] = [:]
        static var isOn = false
    #endif

    @inline(__always)
    static func time<T>(_ name: @autoclosure () -> String, _ work: () throws -> T) rethrows -> T {
        #if DEBUG
            guard isOn else { return try work() }
            let began = CACurrentMediaTime()
            defer { note(name(), CACurrentMediaTime() - began) }
            return try work()
        #else
            return try work()
        #endif
    }

    #if DEBUG
        static func note(_ name: String, _ spent: Double) {
            var entry = table[name] ?? (0, 0, 0)
            entry.calls += 1
            entry.total += spent
            entry.worst = max(entry.worst, spent)
            table[name] = entry
        }

        /// The names in order of what they cost, and nothing kept for the next pass.
        static func drain() -> String {
            defer { table = [:] }
            return table.sorted { $0.value.total > $1.value.total }.prefix(14).map {
                String(format: "%@=%dx%.1fms/%.1f", $0.key, $0.value.calls, $0.value.total * 1000, $0.value.worst * 1000)
            }.joined(separator: " ")
        }
    #endif
}
