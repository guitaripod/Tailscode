import AgentTestSupport
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore
import UIKit

#if DEBUG
    /// `TAILSCODE_BENCH_STREAM=classic|aurora` measures what writing an answer costs the device with
    /// that Stream renderer, in the `performance` log: a chat with four settled answers above it is
    /// opened, a prompt is sent, and a four-thousand-character answer streams back at a fast model's
    /// pace. Over ten seconds of the stream it reports the process's and each thread's CPU, the
    /// instructions, cycles and energy the process and its main thread spent (counts the clock speed
    /// the scheduler picked does not move), how many frames of the wave were painted and what each
    /// cost the main thread, and what each arrival of words cost; then it scrolls the settled transcript top to bottom and back and reports the
    /// main thread and the frames the scroll dropped. `TAILSCODE_BENCH_STREAM_HOLD=1` leaves the
    /// chat open after the answer, for a recording, which `MIDGAR_FILM_SLOW` slows for filming.
    @MainActor
    enum StreamBench {
        static let choice: StreamRenderer? = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_STREAM"]
            .flatMap(StreamRenderer.init(rawValue:))
        static var isOn: Bool { choice != nil }
        private static var frames: [Double] = []
        private static var arrivals: [Double] = []
        private static var measuring = false
        private static var scroll: ScrollProbe?

        static func runIfRequested(in window: UIWindow) {
            guard let choice else { return }
            StreamRendererSetting.set(choice)
            Task { await run(in: window) }
        }

        static func frame(_ milliseconds: Double) {
            if measuring { frames.append(milliseconds) }
        }

        static func arrival(_ milliseconds: Double) {
            if measuring { arrivals.append(milliseconds) }
        }

        private struct Counters {
            var instructions: UInt64 = 0
            var cycles: UInt64 = 0
            var energy: UInt64 = 0
            var mainInstructions: UInt64 = 0
            var mainCycles: UInt64 = 0
        }

        /// The process's instructions, cycles and energy, and the calling thread's instructions and
        /// cycles: counts that do not move with the clock speed the scheduler picked.
        private static func counters() -> Counters {
            var out = Counters()
            let anywhere = UnsafeMutableRawPointer(bitPattern: -2)
            typealias Usage = @convention(c) (Int32, Int32, UnsafeMutableRawPointer) -> Int32
            if let symbol = dlsym(anywhere, "proc_pid_rusage") {
                var info = rusage_info_v6()
                let result = withUnsafeMutablePointer(to: &info) {
                    unsafeBitCast(symbol, to: Usage.self)(getpid(), RUSAGE_INFO_V6, UnsafeMutableRawPointer($0))
                }
                if result == 0 {
                    out.instructions = info.ri_instructions
                    out.cycles = info.ri_cycles
                    out.energy = info.ri_energy_nj
                }
            }
            typealias Counts = @convention(c) (Int32, UnsafeMutableRawPointer, Int) -> Int32
            if let symbol = dlsym(anywhere, "thread_selfcounts") {
                var pair: (UInt64, UInt64) = (0, 0)
                let result = withUnsafeMutablePointer(to: &pair) {
                    unsafeBitCast(symbol, to: Counts.self)(1, UnsafeMutableRawPointer($0), 16)
                }
                if result == 0 {
                    out.mainInstructions = pair.0
                    out.mainCycles = pair.1
                }
            }
            return out
        }

        static func timed<T>(_ note: (Double) -> Void, _ body: () -> T) -> T {
            guard isOn else { return body() }
            let start = ContinuousClock.now
            defer { note(HoldingMotesBench.milliseconds(since: start)) }
            return body()
        }

        private static func run(in window: UIWindow) async {
            try? await Task.sleep(for: .seconds(4))
            guard let stack = (window.rootViewController as? WorkspaceSplitViewController)?.tourStack else {
                MidgarLog.info("STREAM_BENCH no stack", category: .performance)
                return
            }
            let session = AgentSession(
                id: "bench-stream", agentType: .claudeCode, title: "Cold start after a deploy",
                directory: "/Users/demo/dev/bench", createdAt: Date(), updatedAt: Date(),
                model: "claude-fable-5")
            CleanChatLevels.set(.everyWord, for: session.id)
            let backend = MockBackend(
                agentType: .claudeCode, scripts: [session.id: history()], replyTurns: [reply()],
                interactive: true, sessions: [session])
            let chat = ChatViewController(
                viewModel: ChatViewModel(
                    backend: backend, session: session, contextID: DemoWorld.claudeProfile.id,
                    serverName: "bench"))
            ChatNavigator.shared.push(chat, on: stack, animated: false)
            try? await Task.sleep(for: .seconds(3))
            chat.composerDidSend("Walk me through how the cache stays warm across restarts.")
            try? await Task.sleep(for: .seconds(3))
            let label = choice?.rawValue ?? "-"
            await measure(label: "stream", seconds: 10)
            try? await Task.sleep(for: .seconds(12))
            guard ProcessInfo.processInfo.environment["TAILSCODE_BENCH_STREAM_HOLD"] == nil else { return }
            guard let collection = transcript(in: chat.view) else {
                MidgarLog.info("STREAM_BENCH no transcript", category: .performance)
                return
            }
            let probe = ScrollProbe(collection: collection)
            scroll = probe
            let before = HoldingMotesBench.threadSeconds()["main", default: 0]
            let wallStart = ContinuousClock.now
            await probe.sweep(seconds: 6)
            let wall = HoldingMotesBench.milliseconds(since: wallStart) / 1000
            let main = HoldingMotesBench.threadSeconds()["main", default: 0] - before
            MidgarLog.info(
                "STREAM_BENCH \(label) scroll main=\(String(format: "%.1f", main / wall * 100))% frames=\(probe.frames) dropped=\(probe.dropped) worst=\(String(format: "%.1f", probe.worst))ms",
                category: .performance)
            scroll = nil
        }

        private static func measure(label: String, seconds: Double) async {
            frames.removeAll()
            arrivals.removeAll()
            measuring = true
            let threads = HoldingMotesBench.threadSeconds()
            let cpu = HoldingMotesBench.cpuSeconds()
            let counted = counters()
            let start = ContinuousClock.now
            try? await Task.sleep(for: .seconds(seconds))
            measuring = false
            let wall = HoldingMotesBench.milliseconds(since: start) / 1000
            let now = counters()
            MidgarLog.info(
                "STREAM_BENCH \(choice?.rawValue ?? "-") \(label) counts instructions=\((now.instructions - counted.instructions) / 1_000_000)M cycles=\((now.cycles - counted.cycles) / 1_000_000)M energy=\((now.energy - counted.energy) / 1_000_000)mJ main.instructions=\((now.mainInstructions - counted.mainInstructions) / 1_000_000)M main.cycles=\((now.mainCycles - counted.mainCycles) / 1_000_000)M",
                category: .performance)
            let share = (HoldingMotesBench.cpuSeconds() - cpu) / wall * 100
            let spent = HoldingMotesBench.threadSeconds().map { name, value in (name, value - (threads[name] ?? 0)) }
                .filter { $0.1 > 0.005 }.sorted { $0.1 > $1.1 }.prefix(6)
            MidgarLog.info(
                "STREAM_BENCH \(choice?.rawValue ?? "-") \(label) cpu=\(String(format: "%.1f", share))% "
                    + spent.map { "\($0.0)=\(String(format: "%.1f", $0.1 / wall * 100))%" }.joined(separator: " ")
                    + " frames=\(frames.count) \(HoldingMotesBench.summary("frame", frames)) "
                    + "arrivals=\(arrivals.count) \(HoldingMotesBench.summary("arrival", arrivals))",
                category: .performance)
        }

        private static func transcript(in view: UIView) -> UICollectionView? {
            if let collection = view as? UICollectionView { return collection }
            for sub in view.subviews {
                if let found = transcript(in: sub) { return found }
            }
            return nil
        }

        private static func history() -> [MockScriptStep] {
            let origin = Date().addingTimeInterval(-3600)
            var steps: [MockScriptStep] = []
            for turn in 0..<4 {
                let at = origin.addingTimeInterval(Double(turn) * 300)
                steps.append(
                    MockScriptStep(
                        .messageUpserted(
                            ChatMessage(
                                id: "bu\(turn)", role: .user, agentType: .claudeCode,
                                parts: [MessagePart(id: "t", kind: .text(prompts[turn % prompts.count]))],
                                createdAt: at, completedAt: at),
                            replaceParts: true), delay: .zero))
                steps.append(
                    MockScriptStep(
                        .messageUpserted(
                            ChatMessage(
                                id: "ba\(turn)", role: .assistant, agentType: .claudeCode,
                                parts: [MessagePart(id: "t", kind: .text(answer(seed: turn)))],
                                createdAt: at.addingTimeInterval(4), completedAt: at.addingTimeInterval(40),
                                modelID: "claude-fable-5"),
                            replaceParts: true), delay: .zero))
            }
            return steps
        }

        private static let prompts = [
            "Why does the first request after a deploy take four seconds?",
            "Can we keep the warm cache in the same process instead?",
            "What would break if two workers share it?",
            "Fine. Write down the plan before you touch anything.",
        ]

        private static func reply() -> [MockScriptStep] {
            let words = answer(seed: 7) + "\n\n" + answer(seed: 8) + "\n\n" + answer(seed: 9)
            var steps: [MockScriptStep] = [
                MockScriptStep(
                    .messageUpserted(
                        ChatMessage(
                            id: "bench-reply", role: .assistant, agentType: .claudeCode, parts: [],
                            createdAt: Date(), isStreaming: true, modelID: "claude-fable-5"),
                        replaceParts: true), delay: paced(300)),
                MockScriptStep(
                    .partUpserted(messageID: "bench-reply", MessagePart(id: "t", kind: .text(""))),
                    delay: paced(200)),
            ]
            var rest = Substring(words)
            var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
            while !rest.isEmpty {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                let size = 4 + Int(seed >> 59)
                let piece = rest.prefix(size)
                rest = rest.dropFirst(piece.count)
                steps.append(
                    MockScriptStep(
                        .partTextDelta(messageID: "bench-reply", partID: "t", delta: String(piece)),
                        delay: paced(30)))
            }
            return steps
        }

        /// A wait in the scripted reply. A filmed take (`MIDGAR_FILM_SLOW`) streams at half the
        /// bench's pace, the speed of an ordinary fast model rather than the fastest, so the eye can
        /// follow the pen, and stretched by the film's pace so the take plays back at that speed.
        private static func paced(_ milliseconds: Int) -> Duration {
            guard MidgarFilmPace.isSlowed else { return .milliseconds(milliseconds) }
            return MidgarFilmPace.stretched(.milliseconds(milliseconds * 2))
        }

        private static func answer(seed: Int) -> String {
            let openings = [
                "The slow first request is the cache being rebuilt from nothing, not the network.",
                "Keeping it in the process works, as long as the process outlives a deploy.",
                "Two workers sharing one cache is where the trouble starts.",
                "Here is the plan, in the order I would do it.",
            ]
            return """
                ## \(["What is happening", "Why it is slow", "What changes", "The plan"][seed % 4])

                \(openings[seed % openings.count]) Every worker starts cold after a deploy, so the **first request** walks the whole \
                manifest, reads `routes.json` from disk and compiles each template before it can answer. On the staging box \
                that is about *four seconds*, and it happens once per worker, which is why only the first visitor notices.

                - The manifest lives at `/srv/app/current/manifest.json` and is read with a blocking call.
                - Templates compile lazily, so the first page pays for every partial it includes.
                - The warm cache is thrown away with the old process, because it was never written anywhere.

                1. Snapshot the compiled templates to `~/cache/templates.bin` when a worker shuts down cleanly.
                2. Load the snapshot before the listener opens, and fall back to compiling if it is missing or stale.
                3. Stamp the snapshot with the release hash so an old snapshot never serves a new build.

                > A snapshot that is older than the code is worse than no snapshot at all.

                With that in place the first request should land in **under 200 ms**, and the only cost left is reading \
                one file. I would measure it with `wrk -t2 -c8 -d10s` against staging before and after, and keep the \
                numbers in the pull request so the next person can see what changed and why it was worth doing.
                """
        }
    }

    /// Scrolls a transcript from where it stands to its top and back on the display's clock, and
    /// counts the frames that came late.
    @MainActor
    final class ScrollProbe {
        private let collection: UICollectionView
        private var link: CADisplayLink?
        private var began: CFTimeInterval = 0
        private var last: CFTimeInterval = 0
        private var seconds: Double = 0
        private var bottom: CGFloat = 0
        private var finished: CheckedContinuation<Void, Never>?
        private(set) var frames = 0
        private(set) var dropped = 0
        private(set) var worst: Double = 0

        init(collection: UICollectionView) {
            self.collection = collection
        }

        func sweep(seconds: Double) async {
            self.seconds = seconds
            bottom = collection.contentOffset.y
            ScrollDrive.isDriving = true
            await withCheckedContinuation { continuation in
                finished = continuation
                let link = CADisplayLink(target: self, selector: #selector(step(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                link.add(to: .main, forMode: .common)
                self.link = link
            }
            ScrollDrive.isDriving = false
        }

        @objc private func step(_ link: CADisplayLink) {
            if began == 0 {
                began = link.timestamp
                last = link.timestamp
            }
            let gap = link.timestamp - last
            if frames > 0 {
                worst = max(worst, gap * 1000)
                if gap > link.duration * 1.5 { dropped += 1 }
            }
            last = link.timestamp
            frames += 1
            let elapsed = link.timestamp - began
            let half = seconds / 2
            let top = -collection.adjustedContentInset.top
            let travel = elapsed < half ? elapsed / half : max(0, 2 - elapsed / half)
            let eased = 0.5 - cos(travel * .pi) / 2
            collection.contentOffset.y = bottom + (top - bottom) * eased
            guard elapsed >= seconds else { return }
            link.invalidate()
            self.link = nil
            collection.contentOffset.y = bottom
            finished?.resume()
            finished = nil
        }
    }
#endif

