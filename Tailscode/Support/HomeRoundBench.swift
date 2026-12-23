#if DEBUG
    import MidgarCore
    import QuartzCore
    import UIKit

    /// Whether Home keeps the display's pace through what a working day does with it, measured on the
    /// device against a real server whose chats are at work: `TAILSCODE_HOME_ROUND=<rounds>` presses
    /// one of the first chats on the board, reads it for three seconds, goes back, and watches the
    /// board for three seconds, `rounds` times over. Every step writes one `HOME_ROUND` line with
    /// the frames the display had to repeat and the worst wait, and each late frame is told to
    /// `MainSampler`, by the step it fell in. The run ends with each step's sum over every round but
    /// the first, which pays for what only a launch pays for.
    @MainActor
    final class HomeRoundBench: NSObject {
        private enum Step: String, CaseIterable { case press, read, back, watch }

        private struct Tally {
            var frames = 0
            var late = 0
            var worst: Double = 0
            var over: Double = 0

            mutating func add(_ other: Tally) {
                frames += other.frames
                late += other.late
                over += other.over
                worst = max(worst, other.worst)
            }

            var summary: String {
                "frames=\(frames) late=\(late) lateMs=\(Int((over * 1000).rounded())) worst=\(Int((worst * 1000).rounded()))ms"
            }
        }

        private static var running: HomeRoundBench?

        static func startIfAsked(on home: HomeViewController) {
            guard running == nil,
                let rounds = ProcessInfo.processInfo.environment["TAILSCODE_HOME_ROUND"].flatMap(Int.init), rounds > 0
            else { return }
            let bench = HomeRoundBench(home: home)
            running = bench
            Task { await bench.run(rounds) }
        }

        private weak var home: HomeViewController?
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0
        private var step = Step.watch
        private var tally = Tally()
        private var sums: [Step: Tally] = [:]

        private init(home: HomeViewController) { self.home = home }

        private func run(_ rounds: Int) async {
            try? await Task.sleep(for: .seconds(6))
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
            for round in 0..<rounds {
                guard let home, let path = chat(round, in: home) else { break }
                await take(.press, for: 0.8, round) { home.collectionView(home.collectionView, didSelectItemAt: path) }
                await take(.read, for: 2.2, round) {}
                await take(.back, for: 0.8, round) { home.navigationController?.popToViewController(home, animated: true) }
                await take(.watch, for: 2.2, round) {}
            }
            link.invalidate()
            for step in Step.allCases {
                MidgarLog.notice("HOME_ROUND total \(step.rawValue) \((sums[step] ?? Tally()).summary)", category: .performance)
            }
            MidgarLog.flush()
            Self.running = nil
        }

        /// The chats taken in turn, so a round never opens the one the last round left warm.
        private func chat(_ round: Int, in home: HomeViewController) -> IndexPath? {
            let chats = home.collectionView.indexPathsForVisibleItems.sorted().filter {
                if case .chat = home.boardItem(at: $0) { return true }
                return false
            }
            return chats.isEmpty ? nil : chats[round % chats.count]
        }

        private func take(_ step: Step, for seconds: Double, _ round: Int, _ act: () -> Void) async {
            self.step = step
            tally = Tally()
            act()
            try? await Task.sleep(for: .seconds(seconds))
            MidgarLog.notice("HOME_ROUND \(round) \(step.rawValue) \(tally.summary)", category: .performance)
            if round > 0 { sums[step, default: Tally()].add(tally) }
        }

        @objc private func tick(_ link: CADisplayLink) {
            let now = link.timestamp, frame = link.targetTimestamp - link.timestamp
            defer { last = now }
            guard last > 0 else { return }
            let wait = now - last
            tally.frames += 1
            tally.worst = max(tally.worst, wait)
            guard wait > frame * 1.5 else { return }
            tally.late += Int((wait / frame).rounded()) - 1
            tally.over += wait - frame
            MainSampler.shared?.report("home \(step.rawValue) late", since: now - wait, every: wait > 0.045 ? 1 : 6)
        }
    }
#endif
