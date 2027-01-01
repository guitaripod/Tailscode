import Foundation
import Testing

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@testable import TailscodeCore

/// A server as strict as vLLM under a chat template that knows no `none`, as easy as Ollama, or one that
/// has never heard of the field, and what each was asked.
private final class PickyServer: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var heard: [String: [String]] = [:]
    nonisolated(unsafe) private static var rooms: [String: [Int]] = [:]

    static func asked(_ host: String) -> [String] { lock.withLock { heard[host] ?? [] } }

    static func allowed(_ host: String) -> [Int] { lock.withLock { rooms[host] ?? [] } }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PickyServer.self]
        return URLSession(configuration: configuration)
    }

    static func request(_ host: String, model: String = "m", stream: Bool = false) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://\(host):8081/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.httpBody = QuietAsk.body(["model": model, "stream": stream, "max_tokens": 40, "messages": [[String: String]]()])
        return request
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host,
            let body = (try? JSONSerialization.jsonObject(with: Self.body(of: request))) as? [String: Any]
        else { return }
        let effort = body["reasoning_effort"] as? String ?? "unsaid"
        Self.lock.withLock {
            Self.heard[host, default: []].append(effort)
            Self.rooms[host, default: []].append((body["max_tokens"] as? NSNumber)?.intValue ?? 0)
        }
        let takes = ["picky": ["low", "high"], "old": ["unsaid"], "broken": []][host] ?? ["none"]
        let isTaken = takes.contains(effort)
        let refusal =
            host == "broken"
            ? #"{"error":{"message":"out of memory"}}"#
            : #"{"error":{"message":"Unsupported reasoning_effort: \#(effort). Expected one of: low, high.","code":400}}"#
        let answer = #"{"choices":[{"message":{"role":"assistant","content":"A quiet harbour at dawn."}}]}"#
        let response = HTTPURLResponse(
            url: url, statusCode: isTaken ? 200 : 400, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((isTaken ? answer : refusal).utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }
}

@Suite("A model is asked not to think in the word its server takes", .serialized)
struct QuietAskTests {
    init() { QuietAsk.forget() }

    @Test("every ask says none, which is the only word that stops Ollama thinking")
    func everyAskSaysNone() throws {
        let bodies = [
            PlainModel.request(model: "m", raw: "make"),
            try #require(CleanAsk.make(blocks: CleanText.blocks(CleanTranscript.sample), level: .briefing, rules: "")).body(model: "m"),
        ]
        for body in bodies {
            let read = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(read["reasoning_effort"] as? String == "none")
            #expect((read["chat_template_kwargs"] as? [String: Bool])?["enable_thinking"] == false)
        }
    }

    @Test("a server that takes none is asked once")
    func takesNone() async throws {
        let answer = try await QuietAsk.data(for: PickyServer.request("easy"), session: PickyServer.session())
        #expect(answer.status == 200)
        #expect(PickyServer.asked("easy") == ["none"])
        #expect(PickyServer.allowed("easy") == [40])
    }

    @Test("a refused word is answered with the next, and remembered for that model alone")
    func refusedOnce() async throws {
        let session = PickyServer.session()
        #expect(try await QuietAsk.data(for: PickyServer.request("picky"), session: session).status == 200)
        #expect(PickyServer.asked("picky") == ["none", "low"])
        #expect(try await QuietAsk.data(for: PickyServer.request("picky"), session: session).status == 200)
        #expect(PickyServer.asked("picky") == ["none", "low", "low"])
        #expect(try await QuietAsk.data(for: PickyServer.request("picky", model: "other"), session: session).status == 200)
        #expect(PickyServer.asked("picky") == ["none", "low", "low", "none", "low"])
    }

    @Test("a server that does not know the field is asked without it")
    func unknownField() async throws {
        #expect(try await QuietAsk.data(for: PickyServer.request("old"), session: PickyServer.session()).status == 200)
        #expect(PickyServer.asked("old") == ["none", "low", "unsaid"])
        #expect(PickyServer.allowed("old") == [40, 2_040, 2_040], "the room for thoughts is given once")
    }

    @Test("any other refusal is the answer")
    func otherRefusal() async throws {
        #expect(try await QuietAsk.data(for: PickyServer.request("broken"), session: PickyServer.session()).status == 400)
        #expect(PickyServer.asked("broken") == ["none"])
        #expect(!QuietAsk.says(Data("maximum context length is 4096 tokens, reasoning included".utf8)))
    }

    @Test("a stream that is refused starts again and reads whole")
    func streams() async throws {
        let helper = ImageGenHelper(address: "http://picky:8081", model: "streamed")
        let proof = try await YourModelProving.prove(helper, session: PickyServer.session())
        #expect(proof.text == "A quiet harbour at dawn.")
        #expect(PickyServer.asked("picky").suffix(2) == ["none", "low"])
    }

    @Test("who tidies is said with where it runs")
    func tellerLine() {
        let helper = ImageGenHelper(address: "http://arch:8081", model: "m", label: "Glimmer Flash")
        #expect(CleanTellerWords.line(.yours(helper), recipe: .standard).hasPrefix("Glimmer Flash on arch "))
    }
}
