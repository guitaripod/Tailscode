import CodingAgentKit
import CodingAgentKitApple
import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// One of the person's own servers as a place pictures could be made: a tailscode-server from 1.91 says
/// what its machine has and sets it up itself (`GET /setup`, `POST /setup/fix`).
public struct PictureServer: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let url: URL
    let authorization: String?

    public init(id: String, name: String, url: URL, authorization: String? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.authorization = authorization
    }

    /// Nil for a saved entry with no machine of the person's behind it: the demo world, a folder of
    /// chats, an agent's own server that has no such route.
    public init?(profile: ConnectionProfile, password: String?) {
        guard profile.isOwnServer, !profile.isFormer, profile.backend == .claudeCode,
            let host = profile.baseURL.host, !host.isEmpty
        else { return nil }
        self.init(
            id: profile.id, name: profile.name, url: profile.baseURL,
            authorization: password.flatMap { $0.isEmpty ? nil : $0 }.map {
                BasicCredentials(username: profile.username, password: $0).authorizationHeaderValue
            })
    }

    public var host: String { url.host ?? "" }
}

/// The servers a client says the person has. Until it does nothing is asked, so a check, a bench and a
/// drawing tool never reach a real one.
public final class PictureServers: @unchecked Sendable {
    public typealias List = @Sendable () async -> [PictureServer]

    public static let shared = PictureServers()

    private let lock = NSLock()
    private var list: List?

    public init(_ list: List? = nil) { self.list = list }

    public func configure(_ list: @escaping List) { lock.withLock { self.list = list } }

    public func all() async -> [PictureServer] {
        guard let list = lock.withLock({ self.list }) else { return [] }
        return await list()
    }

    func home(on host: String) async -> PictureServer? {
        await all().first { $0.host.caseInsensitiveCompare(host) == .orderedSame }
    }
}

/// What a server said when it was asked about making pictures.
public enum PictureServerAnswer: Sendable, Equatable {
    case report(SetupReport)
    /// A server from before it could set anything up.
    case tooOld
    case wantsPassword
    case unreachable
}

/// The setup wire of a tailscode-server, which is the voice gateway's (`SetupKit`) with the server's own
/// sign-in in front of it.
struct PictureServerWire: Sendable {
    let http: any SetupHTTPFetching

    func report(of home: PictureServer) async -> PictureServerAnswer {
        guard let answer = try? await http.send(request(.get, SetupWire.setupPath, home, timeout: 8)) else { return .unreachable }
        switch answer.status {
        case 200:
            let reports = (try? SetupCodec.decode([SetupReport].self, from: answer.body)) ?? []
            return reports.first { $0.capability == SetupCapability.media }.map(PictureServerAnswer.report) ?? .tooOld
        case 401, 403: return .wantsPassword
        case 404, 405: return .tooOld
        default: return .unreachable
        }
    }

    func start(fix: String, on home: PictureServer) async throws -> SetupJob {
        try await job(request(.post, SetupWire.fixPath, home, body: SetupCodec.encode(SetupFixRequest(fix: fix)), timeout: 20))
    }

    func job(id: String, on home: PictureServer) async throws -> SetupJob {
        try await job(request(.get, "\(SetupWire.jobsPath)/\(id)", home))
    }

    func cancel(job id: String, on home: PictureServer) async throws {
        _ = try? await http.send(request(.delete, "\(SetupWire.jobsPath)/\(id)", home, timeout: 30))
    }

    private func job(_ request: SetupHTTPRequest) async throws -> SetupJob {
        let answer: VoiceHTTPAnswer
        do { answer = try await http.send(request) } catch {
            throw SetupSourceError.unreachable(SetupReading.unreachableAdvice)
        }
        switch answer.status {
        case 200..<300, 409:
            if let job = try? SetupCodec.decode(SetupJob.self, from: answer.body) { return job }
            throw SetupSourceError.gone
        case 404: throw SetupSourceError.gone
        case 401, 403: throw SetupSourceError.wantsPassword
        default: throw SetupSourceError.refused(Localized.text("it could not start setting this up"))
        }
    }

    private func request(
        _ method: SetupHTTPRequest.Method, _ path: String, _ home: PictureServer, body: Data? = nil, timeout: TimeInterval = 6
    ) -> SetupHTTPRequest {
        SetupHTTPRequest(
            method: method, url: home.url.appendingPathComponent(path), authorization: home.authorization, body: body,
            timeout: timeout)
    }
}

/// What a server's report says about making pictures there, read out of its one check.
public struct PictureOffer: Sendable, Equatable {
    static let checkID = "media.install"

    public enum State: Sendable, Equatable {
        /// It can be done with one press.
        case open
        case working
        case ready
        /// Something is in the way that may pass: the disk is full.
        case blocked(String)
        case impossible(String)
    }

    public let state: State
    public let card: String?
    public let bytes: Int64?
    public let freeMB: Int64?
    public let needMB: Int64?
    public let memoryMB: Int64?
    public let port: Int
    public let lastFailure: String?
    /// The Linux it runs, by the name in its `os-release`, from servers that say.
    public let system: String?

    init?(_ report: SetupReport) {
        guard let check = report.checks.first(where: { $0.id == Self.checkID }) else { return nil }
        let facts = SetupFacts(check.facts)
        let reason = facts.text("reason") ?? ""
        switch check.state {
        case .ok: state = .ready
        case .working: state = .working
        case .todo: state = check.fix?.kind == .job ? .open : .blocked(reason)
        case .blocked: state = .blocked(reason)
        case .unavailable: state = .impossible(reason)
        }
        card = facts.text("card").map(Self.short)
        bytes = check.fix?.bytes
        freeMB = facts.integer("freeMB")
        needMB = facts.integer("needMB")
        memoryMB = facts.integer("memoryMB")
        port = facts.integer("port").map(Int.init) ?? ForgeEndpoint.defaultPort
        lastFailure = facts.text("lastFailure")
        system = facts.text("system")
    }

    /// The card without the words every one of them starts with.
    static func short(_ card: String) -> String {
        var name = card
        for word in ["NVIDIA ", "GeForce "] where name.hasPrefix(word) { name.removeFirst(word.count) }
        for word in [" Workstation Edition", " Server Edition"] where name.hasSuffix(word) { name.removeLast(word.count) }
        return name
    }

    /// How good a place this is to start, the best first.
    var rank: Int {
        switch state {
        case .working: return 0
        case .ready: return 1
        case .open: return 2
        case .blocked: return 3
        case .impossible("driver"), .impossible("tailnet"), .impossible("taken"), .impossible("services"): return 4
        case .impossible("system"): return 7
        case .impossible: return 5
        }
    }
}
