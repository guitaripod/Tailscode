import MidgarCore
import TailscodeCore
import UIKit

#if DEBUG
    /// `TAILSCODE_PICKER_BENCH=<rounds>` opens Home's two model pickers the way a finger does and
    /// writes how long each kept a person waiting, to the `performance` log as `PICKER_BENCH`:
    /// `party` is a press on the model pill, `browse` is All models pressed in the party, and
    /// `chooser` is All models with no party under it. `chat party` and `chat browse` are the same
    /// from chats already read and at rest, opened and left one after another, and `chats let go`
    /// says how many of them were gone once they had been left. Each line says the time from the press to
    /// the first frame that holds the picker, to the moment it stands where it rests, the longest
    /// turn of the run loop on the way, and the main thread's own CPU, first round apart from the
    /// rest because an app that has never shown a picker opens it slowest.
    @MainActor
    final class PickerBench: NSObject {
        private static var running: PickerBench?

        static func runIfRequested(in window: UIWindow) {
            guard let value = ProcessInfo.processInfo.environment["TAILSCODE_PICKER_BENCH"],
                let rounds = Int(value), rounds > 0
            else { return }
            let bench = PickerBench(window: window, rounds: rounds)
            running = bench
            Task { await bench.run() }
        }

        private struct Reading {
            var call = 0.0
            var first = 0.0
            var rested = 0.0
            var longest = 0.0
            var cpu = 0.0
        }

        private let window: UIWindow
        private let rounds: Int
        private var link: CADisplayLink?
        private var began = 0.0
        private var cpu = 0.0
        private var lastTick = 0.0
        private var reading = Reading()
        private var label = ""
        private var isWanted: ((UIViewController) -> Bool)?
        private var done: CheckedContinuation<Reading, Never>?

        private init(window: UIWindow, rounds: Int) {
            self.window = window
            self.rounds = rounds
        }

        private var home: HomeViewController? {
            (window.rootViewController as? WorkspaceSplitViewController)?.tourStack
                .viewControllers.first as? HomeViewController
        }

        private func run() async {
            try? await Task.sleep(for: .seconds(8))
            guard let home else {
                say("no home")
                return
            }
            var party: [Reading] = []
            var browse: [Reading] = []
            var chooser: [Reading] = []
            for _ in 0..<rounds {
                party.append(await measure("party", { $0 is PartyViewController }) { home.presentParty() })
                try? await Task.sleep(for: .milliseconds(600))
                if let shown = home.presentedViewController as? PartyViewController {
                    browse.append(await measure("browse", Self.isChooser) { shown.browseAll() })
                }
                await clear(home)
                chooser.append(await measure("chooser", Self.isChooser) { home.benchChooser() })
                await clear(home)
            }
            report("party", party)
            report("browse", browse)
            report("chooser", chooser)
            await runChats(home)
            say("done rounds=\(rounds)")
        }

        private struct Left {
            weak var chat: ChatViewController?
        }

        private func runChats(_ home: HomeViewController) async {
            let isUnread = SessionSeenStore.unreadEvaluator()
            let day = Date().addingTimeInterval(-86_400)
            let quiet = home.viewModel.entries.filter {
                $0.session.updatedAt < day && !isUnread($0.session.id, $0.session.updatedAt)
            }.prefix(3)
            var party: [Reading] = []
            var browse: [Reading] = []
            var left: [Left] = []
            for entry in quiet {
                home.openChat(for: entry)
                try? await Task.sleep(for: .seconds(4))
                guard let chat = home.navigationController?.topViewController as? ChatViewController else { continue }
                left.append(Left(chat: chat))
                party.append(await measure("chat party", { $0 is PartyViewController }) { chat.presentParty() })
                try? await Task.sleep(for: .milliseconds(900))
                if let shown = chat.presentedViewController as? PartyViewController {
                    browse.append(await measure("chat browse", Self.isChooser) { shown.browseAll() })
                }
                await clear(chat)
                chat.navigationController?.popToRootViewController(animated: true)
                try? await Task.sleep(for: .milliseconds(2500))
            }
            report("chat party", party)
            report("chat browse", browse)
            say("chats let go \(left.count { $0.chat == nil }) of \(left.count)")
        }

        private static func isChooser(_ controller: UIViewController) -> Bool {
            (controller as? UINavigationController)?.viewControllers.first is ModelPickerViewController
        }

        private func clear(_ home: UIViewController) async {
            try? await Task.sleep(for: .milliseconds(500))
            home.dismiss(animated: true)
            try? await Task.sleep(for: .milliseconds(1200))
        }

        private func measure(
            _ name: String, _ wanted: @escaping (UIViewController) -> Bool, press: () -> Void
        ) async -> Reading {
            await withCheckedContinuation { continuation in
                done = continuation
                label = name
                isWanted = wanted
                reading = Reading()
                began = CACurrentMediaTime()
                lastTick = began
                cpu = Self.threadCPU()
                press()
                reading.call = (CACurrentMediaTime() - began) * 1000
                let link = CADisplayLink(target: self, selector: #selector(tick))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                link.add(to: .main, forMode: .common)
                self.link = link
            }
        }

        private var shown: UIViewController? {
            var next = window.rootViewController?.presentedViewController
            while let controller = next {
                if isWanted?(controller) == true || controller.children.contains(where: { isWanted?($0) == true }) {
                    return controller
                }
                next = controller.presentedViewController
            }
            return nil
        }

        @objc private func tick() {
            let now = CACurrentMediaTime()
            reading.longest = max(reading.longest, (now - lastTick) * 1000)
            lastTick = now
            let waited = (now - began) * 1000
            guard waited < 4000 else {
                finish()
                return
            }
            guard let controller = shown, let view = controller.presentationController?.presentedView,
                view.window != nil
            else { return }
            if reading.first == 0 {
                reading.first = waited
                return
            }
            guard let live = view.layer.presentation(), let glass = window.layer.presentation()
            else { return }
            let resting = view.layer.convert(view.bounds, to: window.layer)
            let standing = live.convert(live.bounds, to: glass)
            guard abs(standing.minY - resting.minY) < 2, abs(standing.height - resting.height) < 2
            else { return }
            reading.rested = waited
            reading.cpu = Self.threadCPU() - cpu
            finish()
        }

        private func finish() {
            link?.invalidate()
            link = nil
            isWanted = nil
            MainSampler.shared?.report("picker " + label, since: began, every: max(1, rounds - 1))
            let waiting = done
            done = nil
            waiting?.resume(returning: reading)
        }

        private func report(_ name: String, _ all: [Reading]) {
            if let first = all.first { say(line(name + " first", [first])) }
            say(line(name + " after", Array(all.dropFirst())))
        }

        private func line(_ name: String, _ all: [Reading]) -> String {
            func at(_ pick: (Reading) -> Double, _ share: Double) -> Double {
                let sorted = all.map(pick).sorted()
                return sorted.isEmpty
                    ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))]
            }
            return String(
                format:
                    "%@ rounds=%d call p50=%.1f max=%.1f first-frame p50=%.1f max=%.1f in-place p50=%.1f max=%.1f longest p50=%.1f max=%.1f main-cpu p50=%.1f max=%.1f",
                name, all.count, at(\.call, 0.5), at(\.call, 1), at(\.first, 0.5), at(\.first, 1), at(\.rested, 0.5), at(\.rested, 1),
                at(\.longest, 0.5), at(\.longest, 1), at(\.cpu, 0.5), at(\.cpu, 1))
        }

        private static func threadCPU() -> Double {
            Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6
        }

        private func say(_ words: String) {
            MidgarLog.info("PICKER_BENCH \(words)", category: .performance)
        }
    }

    extension HomeViewController {
        /// All models for the machine the composer aims at, as the party's own road opens it.
        fileprivate func benchChooser() {
            guard let aim = composerAim, let backend = viewModel.backend(forProfileID: aim.profile.id)
            else { return }
            presentComposeModelPicker(
                aim: aim, backend: backend, models: ModelCatalog.cached(for: aim.profile.id))
        }
    }
#endif
