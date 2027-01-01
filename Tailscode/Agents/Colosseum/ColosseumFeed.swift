import Foundation
import TailscodeCore

/// What is known of the agents while somebody looks into the Colosseum: the tower, held open for
/// exactly that long, its board whenever one comes, the last hour twice a minute, and a reading a
/// second besides, so ages and what fades move on by themselves. A small window shows no age and no
/// hour: it never asks for the one and reads anew every few seconds for whoever has left.
@MainActor
final class ColosseumFeed {
    private static let hourEvery = 30
    /// A tick this soon after a board has nothing new to say.
    private static let settled: TimeInterval = 0.6

    var news = ColosseumNews()
    /// Whether there has been anything to know yet.
    private(set) var hasSpoken = false
    /// Told each time there is something to read anew.
    var onNews: (() -> Void)?
    private var tasks: [Task<Void, Never>] = []
    private var saidAt = Date.distantPast
    private let isGlimpse: Bool

    init(isGlimpse: Bool = false) { self.isGlimpse = isGlimpse }

    deinit {
        guard !tasks.isEmpty else { return }
        for task in tasks { task.cancel() }
        Task { @MainActor in AgentsHub.shared.release() }
    }

    func resume() {
        guard tasks.isEmpty else { return }
        let hub = AgentsHub.shared
        hub.acquire()
        tasks = [
            Task { [weak self] in
                for await board in await hub.war() {
                    guard !Task.isCancelled, let self else { return }
                    self.news.board = board
                    self.say()
                }
            },
            Task { [weak self, isGlimpse] in
                let every = isGlimpse ? 5 : 1
                var second = 0
                while !Task.isCancelled {
                    if !isGlimpse, second % Self.hourEvery == 0 { self?.news.hour = await hub.hour() }
                    try? await Task.sleep(for: .seconds(every))
                    guard !Task.isCancelled, let self else { return }
                    second += every
                    if Date().timeIntervalSince(self.saidAt) > Self.settled { self.say() }
                }
            },
        ]
    }

    func suspend() {
        guard !tasks.isEmpty else { return }
        for task in tasks { task.cancel() }
        tasks = []
        AgentsHub.shared.release()
    }

    private func say() {
        saidAt = Date()
        hasSpoken = true
        news.isHeard = AgentsHub.shared.isHeard
        onNews?()
    }
}
