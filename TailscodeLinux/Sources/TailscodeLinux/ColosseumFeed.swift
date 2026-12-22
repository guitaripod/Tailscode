import Foundation
import TailscodeCore

/// What is known of the agents while somebody looks into the Colosseum: the tower, held open for
/// exactly that long, its board whenever one comes, the last hour twice a minute, and a reading a
/// second besides, so ages and what fades move on by themselves. For as long, the sidebar's card
/// says what this board says. It is GTK's thread's alone.
final class ColosseumFeed: @unchecked Sendable {
    private static let hourEvery = 30
    /// A tick this soon after a board has nothing new to say.
    private static let settled: TimeInterval = 0.6
    /// How long the tower has to speak first: the world is let in with what is known by then.
    private static let patience: UInt32 = 200

    let source: any AgentsSource
    var news = ColosseumNews()
    /// Told each time there is something to read anew.
    var onNews: () -> Void = {}
    /// Told when the sidebar's card has something else to go by.
    var onBoard: () -> Void = {}
    private var listening: Task<Void, Never>?
    /// The last thing the tower was asked for, which the next one waits for: a way out never
    /// overtakes the way in before it.
    private var asked: Task<Void, Never>?
    private var run = 0
    private var saidAt = Date.distantPast
    /// Whether anything was said since it was last held open.
    private var hasSpoken = false

    init(source: any AgentsSource) { self.source = source }

    var isLive: Bool { listening != nil }

    func resume() {
        guard listening == nil else { return }
        hasSpoken = false
        AgentsRuntime.shared.watching = true
        let source = source, before = asked
        let opening = Task {
            await before?.value
            await source.open()
        }
        asked = opening
        listening = Task { [weak self] in
            await opening.value
            for await board in await source.boards() {
                guard !Task.isCancelled else { return }
                Gtk.onMain { [weak self] in self?.hear(board) }
            }
        }
        run += 1
        pass(second: 0, of: run)
        Gtk.after(Self.patience) { [weak self, run] in
            guard let self, self.run == run, !self.hasSpoken else { return }
            self.say()
        }
    }

    func suspend() {
        guard let listening else { return }
        listening.cancel()
        self.listening = nil
        run += 1
        let source = source, before = asked
        asked = Task {
            await before?.value
            await source.close()
        }
        AgentsRuntime.shared.watching = false
        AgentsRuntime.shared.openBoard = nil
        onBoard()
    }

    private func hear(_ board: AgentBoard) {
        guard isLive else { return }
        news.board = board
        AgentsRuntime.shared.openBoard = board
        onBoard()
        say()
    }

    /// One second after another, for as long as nobody has let go of it.
    private func pass(second: Int, of run: Int) {
        guard run == self.run else { return }
        if second % Self.hourEvery == 0 { askHour() }
        if second > 0, Date().timeIntervalSince(saidAt) > Self.settled { say() }
        Gtk.after(1000) { [weak self] in self?.pass(second: second + 1, of: run) }
    }

    private func askHour() {
        let source = source
        Task { [weak self] in
            let hour = await source.hour()
            Gtk.onMain { [weak self] in self?.news.hour = hour }
        }
    }

    private func say() {
        hasSpoken = true
        saidAt = Date()
        news.isHeard = AgentsRuntime.shared.isHeard
        onNews()
    }
}
