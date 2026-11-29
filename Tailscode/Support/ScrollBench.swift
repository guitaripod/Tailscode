#if DEBUG
    import MidgarCore
    import QuartzCore
    import UIKit

    /// Whether a list keeps the display's full pace while it moves, measured on the device:
    /// `TAILSCODE_SCROLL_BENCH=<chat|home|list>:<passes>:<points a second>` scrolls the chat a
    /// `TAILSCODE_OPEN_SESSION` launch opened (`chat`), Home's board (`home`) or the chat list
    /// beside a conversation (`list`, the iPad's and a phone held sideways) from top to bottom
    /// and back, `passes` times, a display frame at a time the way a finger moves it, asking the
    /// display for 120 Hz. Every pass writes one `SCROLL_BENCH` line: frames shown, the frames the
    /// display had to repeat because the main thread was late (`late`), the worst wait and the
    /// 50th, 95th and 99th percentile frame times; the run ends with the same over every pass.
    @MainActor
    final class ScrollBench: NSObject {
        enum Target: String {
            case chat
            case home
            case list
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
            running = bench
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                bench.begin()
            }
        }

        private weak var view: UIScrollView?
        private let target: Target
        private let passes: Int
        private let speed: CGFloat
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0
        private var headingDown = true
        private var pass = 1
        private var waits: [Double] = []
        private var all: [Double] = []
        private var late = 0
        private var lateAll = 0
        private var expected: Double = 1.0 / 120

        private init(view: UIScrollView, target: Target, passes: Int, speed: Double) {
            self.view = view
            self.target = target
            self.passes = passes
            self.speed = CGFloat(speed)
        }

        private func begin() {
            guard let view else { return }
            ScrollDrive.isDriving = true
            let inset = view.adjustedContentInset
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: -inset.top), animated: false)
            let link = CADisplayLink(target: self, selector: #selector(step))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
            MidgarLog.notice(
                "SCROLL_BENCH start \(target.rawValue) passes=\(passes) speed=\(Int(speed)) height=\(Int(view.contentSize.height)) max=\(view.window?.screen.maximumFramesPerSecond ?? 0)",
                category: .performance)
        }

        @objc private func step(_ link: CADisplayLink) {
            guard let view else { return finish() }
            let now = link.timestamp
            expected = link.targetTimestamp - link.timestamp
            let wait = last == 0 ? expected : now - last
            last = now
            waits.append(wait)
            if wait > expected * 1.5 { late += Int((wait / expected).rounded()) - 1 }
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
        }

        private func endPass() {
            MidgarLog.notice(
                "SCROLL_BENCH \(target.rawValue) pass=\(pass) \(Self.summary(waits, late: late, frame: expected))",
                category: .performance)
            all += waits
            lateAll += late
            waits = []
            late = 0
            pass += 1
        }

        private func finish() {
            link?.invalidate()
            link = nil
            ScrollDrive.isDriving = false
            MidgarLog.notice(
                "SCROLL_BENCH \(target.rawValue) total \(Self.summary(all, late: lateAll, frame: expected))",
                category: .performance)
            MidgarLog.flush()
            Self.running = nil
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
