#if DEBUG
    import MidgarCore
    import QuartzCore
    import TailscodeCore
    import UIKit

    /// Prices what Enhance costs the video studio's main thread. `TAILSCODE_ENHANCE_BENCH=<rounds>`
    /// with `TAILSCODE_ENHANCE_HELPER=<address>` writes a brief out, types after it, takes it back
    /// and asks again through the held button, and logs for each leg the longest turn of the main
    /// run loop, how many overran a frame and how long the thread was busy.
    @MainActor
    final class EnhanceBench {
        private static var running: EnhanceBench?
        private static let brief = "a red fox trots across fresh snow at dawn"

        static func runIfRequested(on studio: VideoForgeViewController) {
            let environment = ProcessInfo.processInfo.environment
            guard running == nil, let rounds = environment["TAILSCODE_ENHANCE_BENCH"].flatMap(Int.init),
                let address = environment["TAILSCODE_ENHANCE_HELPER"]
            else { return }
            let bench = EnhanceBench(studio: studio)
            running = bench
            Task { await bench.run(rounds: rounds, helper: address) }
        }

        private struct Leg {
            var worst: Double = 0
            var busy: Double = 0
            var over8 = 0
            var over16 = 0
            var told = false
        }

        private let studio: VideoForgeViewController
        private var legs: [String: Leg] = [:]
        private var order: [String] = []
        private var leg = ""
        private var woke: CFTimeInterval = 0
        private var observers: [CFRunLoopObserver] = []

        private init(studio: VideoForgeViewController) { self.studio = studio }

        private func run(rounds: Int, helper: String) async {
            let kept = ImageGenStore.helper()
            ImageGenStore.remember(
                helper: ImageGenHelper(
                    address: helper, model: ImageGenHelperModel(id: "bench", name: "Bench")))
            UIApplication.shared.isIdleTimerDisabled = true
            try? await Task.sleep(for: .seconds(15))
            watch()
            for _ in 0..<rounds {
                studio.setPrompt(Self.brief)
                studio.runner.describe(Self.brief)
                studio.promptView.becomeFirstResponder()
                try? await Task.sleep(for: .seconds(1))
                await measure("press", for: 0.3) { studio.enhancePressed() }
                await measure("writing", until: { !self.studio.runner.enhancing }) {}
                await measure("landed", for: 0.8) {}
                await type("type", keys: 30)
                await measure("undo", for: 0.6) { studio.enhancePressed() }
                studio.promptView.resignFirstResponder()
                try? await Task.sleep(for: .seconds(1))
                await measure("hold", for: 0.6) {
                    studio.enhancement.requestNow(for: Self.brief)
                    studio.presentEnhanceOverlay(original: Self.brief)
                }
                await measure("waiting", until: { self.studio.enhancement.status != .generating }) {}
                await measure("card", for: 0.8) {}
                await measure("use", for: 0.8) {
                    guard case .ready(let prompts) = studio.enhancement.status,
                        let prompt = prompts.first, let overlay = studio.enhanceOverlay
                    else { return }
                    studio.enhanceOverlay(overlay, didChoose: prompt)
                }
                await measure("undo", for: 0.6) { studio.enhancePressed() }
                studio.enhancement.mode = .coding
                studio.enhancement.mode = .video
            }
            for observer in observers { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
            ImageGenStore.remember(helper: kept)
            for name in order {
                guard let leg = legs[name] else { continue }
                MidgarLog.info(
                    "ENHANCE_BENCH \(name) worst=\(Self.ms(leg.worst)) busy=\(Self.ms(leg.busy / Double(rounds))) over8=\(leg.over8) over16=\(leg.over16)",
                    category: .performance)
            }
            MidgarLog.info("ENHANCE_BENCH_END", category: .performance)
        }

        private static func ms(_ seconds: Double) -> String { String(format: "%.1f", seconds * 1000) }

        private func measure(
            _ name: String, for seconds: Double = 0, until done: (() -> Bool)? = nil,
            _ act: () -> Void
        ) async {
            let began = CACurrentMediaTime()
            defer {
                if name != "type", legs[name]?.told != true {
                    legs[name]?.told = true
                    MainSampler.shared?.report("leg \(name)", since: began)
                }
            }
            if legs[name] == nil {
                legs[name] = Leg()
                order.append(name)
            }
            leg = name
            woke = CACurrentMediaTime()
            act()
            if let done {
                while !done() { try? await Task.sleep(for: .milliseconds(20)) }
            } else {
                try? await Task.sleep(for: .seconds(seconds))
            }
            leg = ""
        }

        private func type(_ name: String, keys: Int) async {
            let began = CACurrentMediaTime()
            defer { MainSampler.shared?.report("leg \(name)", since: began) }
            for key in 0..<keys {
                await measure(name, for: 0.05) {
                    studio.promptView.insertText(key % 6 == 5 ? " " : "a")
                }
            }
        }

        private func watch() {
            let start = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, Int.min) {
                [weak self] _, _ in MainActor.assumeIsolated { self?.woke = CACurrentMediaTime() }
            }
            let end = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, Int.max) {
                [weak self] _, _ in MainActor.assumeIsolated { self?.settle() }
            }
            for observer in [start, end].compactMap({ $0 }) {
                CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
                observers.append(observer)
            }
        }

        private func settle() {
            guard !leg.isEmpty, woke > 0, var tally = legs[leg] else { return }
            let now = CACurrentMediaTime()
            let spent = now - woke
            woke = now
            tally.worst = max(tally.worst, spent)
            tally.busy += spent
            if spent > 0.008 { tally.over8 += 1 }
            if spent > 0.0167 { tally.over16 += 1 }
            legs[leg] = tally
        }
    }
#endif
