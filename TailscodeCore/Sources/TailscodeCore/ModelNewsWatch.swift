import CodingAgentKit
import Foundation

/// The desk's clock for catalog news. A desk stays open for days and a new model is published on
/// nobody's schedule, so every server is asked what it runs once at launch and again every six
/// hours; `ModelCatalogStore` compares each answer with the last and `ModelNews` keeps the news.
/// The interval holds across windows and relaunches, so reopening the app twelve times a day asks
/// each server twice.
public enum ModelNewsWatch {
    static let sweptKey = "tailscode.modelNews.swept"
    public static let interval: TimeInterval = 6 * 3_600

    /// How long until the next sweep is owed; zero when it is owed now.
    public static func due(now: Date = Date()) -> TimeInterval {
        let last = UserDefaults.standard.double(forKey: sweptKey)
        return max(0, last + interval - now.timeIntervalSince1970)
    }

    /// Asks every server what it runs, if a sweep is owed, and answers whether it asked.
    @discardableResult
    public static func sweepIfDue(
        _ servers: [(profileID: String, backend: any CodingAgentBackend)], now: Date = Date()
    ) async -> Bool {
        guard !ModelNews.isMuted, due(now: now) == 0, !servers.isEmpty else { return false }
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: sweptKey)
        for server in servers {
            await ModelCatalogStore.refresh(profileID: server.profileID, backend: server.backend)
        }
        return true
    }

    /// Sweeps now and then every interval for as long as the task lives, reading the servers
    /// afresh each time so one added since launch is asked too. A desk cancels the task to stop.
    public static func run(
        servers: @escaping @Sendable () async -> [(profileID: String, backend: any CodingAgentBackend)]
    ) async {
        try? await Task.sleep(for: .seconds(20))
        while !Task.isCancelled {
            await sweepIfDue(await servers())
            let wait = max(60, due())
            try? await Task.sleep(for: .seconds(wait))
        }
    }
}
