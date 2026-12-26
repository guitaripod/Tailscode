import CodingAgentKit
import Foundation

/// Images and video are proven by the client, not by a daemon: this source runs `MediaDoctor` against
/// the renderer a target names and serves its `SetupReport` to the desk exactly as the voice
/// gateway's `/setup` is served, so the checklist, the server screen's row and the poller are the
/// same machinery for both.
///
/// The doctor's look at a machine is ten small requests, so the desk's poll is answered from
/// `MediaReadiness` whenever a look younger than `freshness` is held: the video board, the picture
/// studios and a visible checklist share one look rather than each taking their own. A machine that is
/// up but has no ComfyUI answering, and that this device has never used as a renderer, is `absent`,
/// which the server screen reads as the single quiet invitation instead of a red state; one that
/// cannot be spoken to at all is `unreachable`, which the server screen does not draw.
///
/// Where the renderer's machine runs a tailscode-server that can set it up (`PictureServer`), and no
/// ComfyUI answers there yet, the server's own offer is a check among the doctor's, and its job is the
/// one the desk starts and follows. A server that cannot, or is older, leaves the commands to copy.
public struct MediaSetupSource: SetupSource {
    public let capability = SetupCapability.media

    public static let freshness: TimeInterval = 6

    private let readiness: MediaReadiness
    private let homes: PictureServers
    private let wire: PictureServerWire
    private let used: @Sendable (ForgeEndpoint) -> Bool
    private let now: @Sendable () -> Date

    public init(
        readiness: MediaReadiness = .shared, homes: PictureServers = .shared,
        http: any SetupHTTPFetching = URLSessionSetupHTTP(),
        used: @escaping @Sendable (ForgeEndpoint) -> Bool = MediaSetupSource.hasUsed,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.readiness = readiness
        self.homes = homes
        wire = PictureServerWire(http: http)
        self.used = used
        self.now = now
    }

    public static func hasUsed(_ endpoint: ForgeEndpoint) -> Bool {
        ForgeStore.endpoint() == endpoint || ForgeStore.renderers().contains { $0.endpoint == endpoint }
    }

    public func report(for target: SetupTarget) async -> SetupSourceAnswer {
        guard let endpoint = target.forgeEndpoint else {
            return .unreachable(Localized.text("nothing here can check this"))
        }
        let verdict = await look(at: endpoint)
        if !verdict.isAnswering, let offered = await offer(on: endpoint, beside: verdict.report) {
            return used(endpoint) || offered.job != nil || !offered.available ? .report(offered) : .absent(offered)
        }
        if verdict.isAnswering || verdict.isStarting || used(endpoint) { return .report(verdict.report) }
        switch verdict.comfy {
        case .timedOut:
            return .unreachable(ForgeEndpoint.sentence(for: .timedOut, host: endpoint.host))
        case .unresolved:
            return .unreachable(ForgeEndpoint.sentence(for: .nameNotResolved, host: endpoint.host))
        case .answering, .starting, .refused, .loopbackOnly, .notComfy:
            return .absent(verdict.report)
        }
    }

    public func start(fix: String, for target: SetupTarget) async throws -> SetupJob {
        guard let home = await home(of: target) else {
            throw SetupSourceError.refused(Localized.text("nothing here can do this"))
        }
        return try await wire.start(fix: fix, on: home)
    }

    /// A job that ended well has put a ComfyUI where the last look found none, so that look is let go.
    public func job(id: String, for target: SetupTarget) async throws -> SetupJob {
        guard let home = await home(of: target) else { throw SetupSourceError.gone }
        let job = try await wire.job(id: id, on: home)
        if job.state.isSettled, let endpoint = target.forgeEndpoint { await readiness.forget(endpoint) }
        return job
    }

    public func cancel(job id: String, for target: SetupTarget) async throws {
        guard let home = await home(of: target) else { return }
        try await wire.cancel(job: id, on: home)
    }

    private func home(of target: SetupTarget) async -> PictureServer? {
        guard let endpoint = target.forgeEndpoint else { return nil }
        return await homes.home(on: endpoint.host)
    }

    /// The doctor's report with the server's offer in it, or nil when the server has none that changes
    /// anything. A machine with no graphics card is said to be one, because no command would help.
    private func offer(on endpoint: ForgeEndpoint, beside found: SetupReport) async -> SetupReport? {
        guard let home = await homes.home(on: endpoint.host), case .report(let report) = await wire.report(of: home),
            let offer = PictureOffer(report), offer.port == endpoint.port
        else { return nil }
        switch offer.state {
        case .ready: return nil
        case .impossible(let reason): return reason == "card" ? report : nil
        case .open, .working, .blocked:
            var joined = found
            joined.checks += report.checks
            joined.job = report.job
            return joined
        }
    }

    private func look(at endpoint: ForgeEndpoint) async -> MediaVerdict {
        if let held = await readiness.cached(for: endpoint), now().timeIntervalSince(held.at) < Self.freshness {
            return held
        }
        return await readiness.verdict(for: endpoint, force: true)
    }
}
