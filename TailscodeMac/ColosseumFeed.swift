import Foundation
import TailscodeCore

/// What is known of the agents while somebody looks into the Colosseum: the tower, held open for
/// exactly that long, its board whenever one comes, the last hour twice a minute, and a reading a
/// second besides, so ages and what fades move on by themselves.
@MainActor
final class ColosseumFeed {
    private static let hourEvery = 30
    /// A tick this soon after a board has nothing new to say.
    private static let settled: TimeInterval = 0.6

    let source: any AgentsFeed
    var news = ColosseumNews()
    /// Told each time there is something to read anew.
    var onNews: (() -> Void)?
    private var ticker: Task<Void, Never>?
    private var saidAt = Date.distantPast

    init(source: any AgentsFeed) {
        self.source = source
    }

    isolated deinit { suspend() }

    var isOpen: Bool { ticker != nil }

    func resume() {
        guard ticker == nil else { return }
        source.open { [weak self] board in
            self?.news.board = board
            self?.say()
        }
        ticker = Task { [weak self, source] in
            var second = 0
            while !Task.isCancelled {
                if second % Self.hourEvery == 0 { self?.news.hour = await source.hour() }
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                second += 1
                if Date().timeIntervalSince(self.saidAt) > Self.settled { self.say() }
            }
        }
    }

    func suspend() {
        guard let ticker else { return }
        ticker.cancel()
        self.ticker = nil
        source.close()
    }

    private func say() {
        saidAt = Date()
        news.isHeard = source.isHeard
        onNews?()
    }
}
