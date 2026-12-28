import ActivityKit
import MidgarCore
import SwiftUI
import TailscodeCore
import UIKit

#if DEBUG
    /// `TAILSCODE_BENCH_CARD=<rows>` prices one drawing of a Live Activity board of `rows` working
    /// chats, which `TailscodeWidget` pays for every write and every push: once launch has settled
    /// each presentation is built and laid out from nothing, the way WidgetKit archives it, and the
    /// `performance` log says the main thread's own CPU for each, in milliseconds a drawing. The
    /// archiving itself is the system's and not in the figure; laying out was nearly all of it in
    /// the stacks MetricKit brought back from an iPhone Air.
    ///
    /// `TAILSCODE_BENCH_CARD=live:<rows>:<gap>:<writes>` stands a real board instead and writes it
    /// `writes` times, `gap` seconds apart, for a reader of the widget process's own CPU outside the
    /// app; the log says when the writes begin and end. `studio:<gap>:<writes>` does the same with the
    /// Studio's card, a picture of a press of nine landing at every write. `studio-late:<seconds>` stands
    /// that card once, expected in so many seconds and never written again, to be looked at after them.
    @MainActor
    enum LiveActivityBench {
        private static let drawings = 30

        static func runIfRequested() {
            guard let asked = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_CARD"] else { return }
            let live = asked.split(separator: ":").dropFirst().compactMap { Double($0) }
            Task {
                try? await Task.sleep(for: .seconds(6))
                if asked.hasPrefix("studio-late:"), live.count == 1 {
                    await standLate(due: live[0])
                } else if asked.hasPrefix("studio:"), live.count == 2 {
                    await writeStudio(gap: live[0], writes: Int(live[1]))
                } else if live.count == 3 {
                    await write(rows: Int(live[0]), gap: live[1], writes: Int(live[2]))
                } else if let rows = Int(asked) {
                    run(rows: rows)
                }
            }
        }

        private static func write(rows: Int, gap: Double, writes: Int) async {
            for standing in Activity<BoardActivityAttributes>.activities {
                await standing.end(nil, dismissalPolicy: .immediate)
            }
            let began = Date()
            let task = UIApplication.shared.beginBackgroundTask()
            defer { UIApplication.shared.endBackgroundTask(task) }
            guard
                let activity = try? Activity.request(
                    attributes: BoardActivityAttributes(profileID: "bench", serverName: "studio"),
                    content: BoardDeck.content(board(rows: rows, write: 0, began: began)), pushType: nil)
            else {
                MidgarLog.info("CARD_BENCH no board: Live Activities are off", category: .performance)
                return
            }
            try? await Task.sleep(for: .seconds(4))
            MidgarLog.info("CARD_BENCH begins rows=\(rows) gap=\(gap) writes=\(writes)", category: .performance)
            for write in 1...max(1, writes) {
                await activity.update(BoardDeck.content(board(rows: rows, write: write, began: began)))
                try? await Task.sleep(for: .seconds(gap))
            }
            MidgarLog.info("CARD_BENCH ends rows=\(rows) writes=\(writes)", category: .performance)
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        private static func writeStudio(gap: Double, writes: Int) async {
            for standing in Activity<StudioActivityAttributes>.activities {
                await standing.end(nil, dismissalPolicy: .immediate)
            }
            let began = Date()
            let task = UIApplication.shared.beginBackgroundTask()
            defer { UIApplication.shared.endBackgroundTask(task) }
            guard let first = studio(landed: 0, began: began),
                let activity = try? Activity.request(attributes: StudioActivityAttributes(), content: first)
            else {
                MidgarLog.info("CARD_BENCH no card: Live Activities are off", category: .performance)
                return
            }
            try? await Task.sleep(for: .seconds(4))
            MidgarLog.info("CARD_BENCH begins studio gap=\(gap) writes=\(writes)", category: .performance)
            for write in 1...max(1, writes) {
                if let next = studio(landed: write, began: began) { await activity.update(next) }
                try? await Task.sleep(for: .seconds(gap))
            }
            MidgarLog.info("CARD_BENCH ends studio writes=\(writes)", category: .performance)
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        private static func standLate(due: Double) async {
            for standing in Activity<StudioActivityAttributes>.activities {
                await standing.end(nil, dismissalPolicy: .immediate)
            }
            guard var card = studio(landed: 8, began: Date())?.state.card else { return }
            card.due = Date().addingTimeInterval(due)
            card.isWatched = true
            _ = try? Activity.request(
                attributes: StudioActivityAttributes(),
                content: ActivityContent(
                    state: StudioActivityAttributes.ContentState(card: card), staleDate: card.staleAt()))
            MidgarLog.info("CARD_BENCH stands a studio card due in \(due) s", category: .performance)
        }

        /// The Studio's card once `landed` pictures of a press of nine are here and the next is being painted.
        private static func studio(
            landed: Int, began: Date
        ) -> ActivityContent<StudioActivityAttributes.ContentState>? {
            let job = ImageGenJob(
                endpoint: ImageGenEndpoint(host: "studio"),
                ask: ImageGenAsk(prompt: "A lighthouse on a red cliff at dusk, long shadows, calm water below"),
                seed: 1, askedAt: began, phase: .painting)
            guard var card = StudioCard(pictures: ImageGenOverview([job])) else { return nil }
            card.since = began
            card.due = Date().addingTimeInterval(40 * Double(max(1, 9 - landed)))
            card.more = max(0, 8 - landed)
            return ActivityContent(
                state: StudioActivityAttributes.ContentState(card: card), staleDate: card.staleAt())
        }

        private static func run(rows: Int) {
            let began = Date()
            var said: [String] = []
            var whole = 0.0
            for (name, size, view) in presentations {
                _ = price(size, drawings: 4) { view(model(rows: rows, write: $0, began: began)) }
                let cost = price(size, drawings: drawings) { view(model(rows: rows, write: $0, began: began)) }
                whole += cost
                said.append(String(format: "%@=%.2f", name, cost))
            }
            MidgarLog.info(
                "CARD_BENCH rows=\(rows) whole=\(String(format: "%.2f", whole))ms " + said.joined(separator: " "),
                category: .performance)
        }

        private static let presentations: [(String, CGSize, (BoardModel) -> AnyView)] = [
            ("lock", CGSize(width: 372, height: 160), { AnyView(BoardLockScreen(model: $0, drawsGround: true)) }),
            ("small", CGSize(width: 170, height: 80), { AnyView(SmallBoard(model: $0)) }),
            ("title", CGSize(width: 220, height: 40), { AnyView(BoardIslandTitle(model: $0)) }),
            ("rows", CGSize(width: 340, height: 110), { AnyView(BoardIslandRows(model: $0)) }),
            ("trailing", CGSize(width: 60, height: 36), { AnyView(BoardIslandTrailing(model: $0)) }),
            ("orb", CGSize(width: 40, height: 40), { AnyView($0.lead.map { CardOrb(model: $0, size: 34) }) }),
            ("dot", CGSize(width: 22, height: 22), { AnyView($0.lead.map { IslandDot(model: $0, size: 22) }) }),
        ]

        /// The main thread's milliseconds for one drawing of `view` in a place `size` across.
        private static func price(_ size: CGSize, drawings: Int, _ view: (Int) -> AnyView) -> Double {
            let before = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for drawing in 0..<drawings {
                autoreleasepool {
                    let host = UIHostingController(rootView: view(drawing))
                    host.view.frame = CGRect(origin: .zero, size: size)
                    _ = host.sizeThatFits(in: size)
                    host.view.setNeedsLayout()
                    host.view.layoutIfNeeded()
                }
            }
            return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - before) / 1e6 / Double(drawings)
        }

        /// The board as it stands after `write` writes: every row on another tool, its last minute
        /// moved along, its clock running from where it began.
        private static func board(rows: Int, write: Int, began: Date) -> BoardActivityAttributes.ContentState {
            let tools = ["Bash", "Read", "Edit", "Grep"]
            let standing = (0..<rows).map { index -> BoardActivityAttributes.ContentState.Row in
                var state = CardSamples.working(now: began).state
                state.title = "Chat number \(index + 1) of the board"
                state.lastTool = tools[(write + index) % tools.count]
                state.toolCount = 14 + write
                state.brief?.moved = Date()
                state.brief?.ultra = index.isMultiple(of: 2) ? true : nil
                return BoardActivityAttributes.ContentState.Row(id: "bench-\(index)", card: state)
            }
            return BoardActivityAttributes.ContentState.fitted(standing, news: nil)
        }

        private static func model(rows: Int, write: Int, began: Date) -> BoardModel {
            BoardModel(state: board(rows: rows, write: write, began: began), server: "studio", isStale: false)
        }
    }
#endif
