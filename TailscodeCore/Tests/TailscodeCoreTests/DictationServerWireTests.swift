import CodingAgentKit
import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import Testing

@testable import TailscodeCore

@Suite("Dictation: the server on the wire", .serialized)
struct DictationServerWireTests {
    @Test("A probe reads the model the server lists and transcribes the spoken clip")
    func probes() async throws {
        StubTranscription.answer = { request in
            if request.url?.path.hasSuffix("/v1/models") == true {
                return (200, Data(#"{"data":[{"id":"nemotron"}]}"#.utf8))
            }
            return (200, Data(#"{"text":"dictation test"}"#.utf8))
        }
        let session = StubTranscription.session()
        let (server, answer) = try await DictationServerProbe.run("arch:8080", session: session)
        #expect(server.address == "http://arch:8080")
        #expect(server.model == "nemotron")
        #expect(server.name == "nemotron")
        #expect(answer.text == "dictation test")
        #expect(answer.milliseconds >= 0)
    }

    @Test("A server of many models is asked for the one that transcribes, in the take's language")
    func picksTheEars() async throws {
        let list = Data(
            #"{"data":[{"id":"flint"},{"id":"kokoro-tts"},{"id":"large-v3","name":"Whisper Large v3"}]}"#.utf8)
        #expect(DictationServerClient.hearingModel(in: list) == "large-v3")
        #expect(DictationServerClient.hearingModel(in: Data(#"{"data":[{"id":"nemotron"}]}"#.utf8)) == "nemotron")
        let body = DictationServerClient.body(
            boundary: "b", wav: Data(), model: "large-v3", vocabulary: [], language: "fi-FI")
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains("name=\"language\"\r\n\r\nfi\r\n"))
    }

    @Test("Looking finds the model that hears, one in memory first, and never a voice or a chat model")
    func finds() {
        func candidate(_ model: String, _ running: Bool?, _ port: Int) -> YourModelCandidate {
            YourModelCandidate(address: "http://arch:\(port)", model: model, running: running, machine: "arch")
        }
        func server(_ port: Int, _ models: [YourModelCandidate]) -> YourModelServer {
            YourModelServer(address: "http://arch:\(port)", software: nil, machine: "arch", models: models)
        }
        let chat = server(1, [candidate("qwen3-4b", true, 1), candidate("whisper-large-v3", false, 1)])
        let warm = server(2, [candidate("parakeet-tdt", true, 2)])
        #expect(DictationEarsFinder.best([chat])?.model == "whisper-large-v3")
        #expect(DictationEarsFinder.best([chat, warm])?.model == "parakeet-tdt")
        #expect(DictationEarsFinder.best([server(3, [candidate("qwen-tts", true, 3)])]) == nil)
        #expect(!DictationEarsFinder.transcribes(["disaster-7b"]))
        #expect(DictationEarsFinder.transcribes(["nemo-asr"]))
    }

    @Test("A server is woken after a quiet while, not at every take")
    func wakes() {
        let awake = DictationServerAwake()
        let server = DictationServer(address: "arch:1", model: "w")
        let now = Date()
        #expect(!awake.isAwake(server, at: now))
        awake.note(server, at: now)
        #expect(awake.isAwake(server, at: now.addingTimeInterval(60)))
        #expect(!awake.isAwake(server, at: now.addingTimeInterval(300)))
    }

    @Test("A refusal is a refusal, not an empty transcript")
    func refuses() async {
        StubTranscription.answer = { _ in (401, Data()) }
        let session = StubTranscription.session()
        await #expect(throws: DictationServerError.rejected(401)) {
            _ = try await DictationServerProbe.run("arch:8080", session: session)
        }
    }
}

private final class StubTranscription: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answer: ((URLRequest) -> (Int, Data))?
    private static let lock = NSLock()

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubTranscription.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let answer = Self.answer
        Self.lock.unlock()
        guard let answer, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (code, data) = answer(request)
        let response = HTTPURLResponse(
            url: url, statusCode: code, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
