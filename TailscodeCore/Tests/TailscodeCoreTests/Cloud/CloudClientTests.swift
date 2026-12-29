import Foundation
import Testing

@testable import TailscodeCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@Suite("Bringing a finished cloud picture here")
struct CloudClientTests {
    private struct Door: CloudDoor {
        let base = URL(string: "https://cloud.test/v1/intelligence")!
        func headers(renewed: Bool) async throws -> [String: String] { [:] }
        func device() async -> String? { nil }
        func attachment(at path: String) async -> CloudAttachment? { nil }
        func marked(_ data: Data) async -> Data { data + [1] }
    }

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [String] = []
        var lines: [String] { lock.withLock { held } }
        func add(_ line: String) { lock.withLock { held.append(line) } }
    }

    private let log = Log()

    private func fetch(_ name: String, _ page: StubPages.Page) async throws -> Data {
        let path = "cloud.test/r2/kept-secret/\(name).jpg"
        StubPages.serve(path, page)
        let log = log
        let client = CloudClient(
            door: Door(), session: URLSession(configuration: StubPages.configuration()), note: { log.add($0) },
            model: { nil })
        return try await client.fetch(
            CloudPainted(url: URL(string: "https://\(path)")!, maker: "Google", model: "standard", size: .oneK, counted: 1))
    }

    @Test("a picture that comes is marked as made by a model, and nothing is noted")
    func comes() async throws {
        let picture = PretendCloud.jpeg(width: 64, height: 64)
        #expect(try await fetch("comes", .init(type: "image/jpeg", body: picture)) == picture + [1])
        #expect(log.lines.isEmpty)
    }

    @Test("one the server has let go is gone and is not asked for again")
    func gone() async {
        await #expect(throws: CloudRefusal(.gone)) { try await fetch("gone", .init(status: 404)) }
        #expect(log.lines.isEmpty)
    }

    @Test("one that is turned away is tried again, and the log says why without its address")
    func turnedAway() async {
        await #expect(throws: URLError.self) { try await fetch("turned", .init(status: 400)) }
        await #expect(throws: URLError.self) { try await fetch("cut", .init(failure: true)) }
        await #expect(throws: CloudRefusal(.silent)) { try await fetch("page", .init(body: Data("sign in".utf8))) }
        #expect(log.lines.count == 3)
        #expect(log.lines.first?.contains("400") == true)
        #expect(!log.lines.contains { $0.contains("kept-secret") })
    }
}
