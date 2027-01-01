#if DEBUG
    import MidgarCore
    import QuartzCore
    import UIKit

    /// Whether Home's slide to the Studio and back is drawn at the display's fastest all the way, measured on
    /// a device nobody is touching: `TAILSCODE_SLIDE_BENCH=<rounds>` drags the Studio in and off again that
    /// many times. The drag comes from a timer of its own, as touches do, and so asks the display for nothing:
    /// what keeps the rate up has to be the slide. Each part of each way writes one `SLIDE_BENCH` line with the
    /// frames it got, their rate, and the waits longer than a frame and a half of the display's fastest. The
    /// first round pays for what only a launch pays for and is left out of the sums.
    @MainActor
    final class SlideBench: NSObject {
        private enum Part: String, CaseIterable { case drag, settle }

        private struct Tally {
            var gaps: [Double] = []

            func summary(fastest: Double) -> String {
                guard !gaps.isEmpty else { return "frames=0" }
                let time = gaps.reduce(0, +)
                let late = gaps.filter { $0 > 1.5 / fastest }
                return String(
                    format: "frames=%d hz=%.1f late=%d worst=%.1fms", gaps.count, Double(gaps.count) / time, late.count,
                    (gaps.max() ?? 0) * 1000)
            }
        }

        private static var running: SlideBench?
        private static let drag: TimeInterval = 0.8

        static func startIfAsked(on home: HomeViewController) {
            guard running == nil,
                let rounds = ProcessInfo.processInfo.environment["TAILSCODE_SLIDE_BENCH"].flatMap(Int.init), rounds > 0
            else { return }
            let bench = SlideBench(home: home)
            running = bench
            Task { await bench.run(rounds) }
        }

        private weak var home: HomeViewController?
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0
        private var tally = Tally()
        private var sums: [String: Tally] = [:]

        private init(home: HomeViewController) { self.home = home }

        private func run(_ rounds: Int) async {
            try? await Task.sleep(for: .seconds(6))
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = MidgarFrameRate.follow.range()
            link.add(to: .main, forMode: .common)
            self.link = link
            for round in 0...rounds {
                for way in [DepthSlide.Way.cover, .uncover] { await take(way, round) }
            }
            link.invalidate()
            for (name, sum) in sums.sorted(by: { $0.key < $1.key }) {
                MidgarLog.notice("SLIDE_BENCH total \(name) \(sum.summary(fastest: fastest))", category: .performance)
            }
            MidgarLog.notice("SLIDE_BENCH end", category: .performance)
            MidgarLog.flush()
            Self.running = nil
        }

        private var fastest: Double { Double(MidgarFrameRate.fastest()) }

        private func take(_ way: DepthSlide.Way, _ round: Int) async {
            guard let reveal = home?.studioReveal else { return }
            reveal.benchBegin(way)
            try? await Task.sleep(for: .milliseconds(150))
            guard reveal.isMoving else {
                return MidgarLog.error("SLIDE_BENCH \(round) \(way) never started", category: .performance)
            }
            begin()
            let start = CACurrentMediaTime()
            while CACurrentMediaTime() - start < Self.drag {
                reveal.benchFollow(0.7 * (CACurrentMediaTime() - start) / Self.drag)
                try? await Task.sleep(for: .milliseconds(8), tolerance: .zero)
            }
            end(way, .drag, round)
            reveal.benchRelease()
            begin()
            while reveal.isMoving { try? await Task.sleep(for: .milliseconds(4), tolerance: .zero) }
            end(way, .settle, round)
            try? await Task.sleep(for: .seconds(1.5))
        }

        private func begin() {
            tally = Tally()
            last = 0
        }

        private func end(_ way: DepthSlide.Way, _ part: Part, _ round: Int) {
            let name = "\(way) \(part.rawValue)"
            MidgarLog.notice("SLIDE_BENCH \(round) \(name) \(tally.summary(fastest: fastest))", category: .performance)
            if round > 0 { sums[name, default: Tally()].gaps += tally.gaps }
        }

        @objc private func tick(_ link: CADisplayLink) {
            defer { last = link.timestamp }
            if last > 0 { tally.gaps.append(link.timestamp - last) }
        }
    }
#endif
