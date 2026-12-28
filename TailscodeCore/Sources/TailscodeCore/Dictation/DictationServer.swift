import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A transcription server on the person's own network, chosen the way a model is: an address, the
/// model it answers for, and a name to show. The engine on this device still hears every word; the
/// server is asked again once a take ends, and what it heard replaces the same words when it answers
/// in time. Nothing is sent while the person is speaking.
public struct DictationServer: Codable, Sendable, Equatable {
    /// The base address, normalised to a scheme, a host and an optional port with no `/v1` tail.
    public var address: String
    /// The model the server should transcribe with, as its `/v1/models` names it. Empty asks the
    /// server to pick, which some do.
    public var model: String
    /// What the person sees: the model's name, or the machine's when it has none.
    public var name: String

    public init(address: String, model: String = "", name: String = "") {
        self.address = Self.normalise(address) ?? address
        self.model = model
        self.name = name
    }

    public var baseURL: URL? { URL(string: address) }

    public var transcriptionsURL: URL? { baseURL?.appendingPathComponent("v1/audio/transcriptions") }

    public var modelsURL: URL? { baseURL?.appendingPathComponent("v1/models") }

    /// What the settings row says under "Ears".
    public var label: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? address : trimmed
    }

    /// An address a person typed, as a base URL: a missing scheme is `http`, a trailing slash and a
    /// pasted `/v1` are dropped, and anything without a host is not an address at all.
    public static func normalise(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var parts = URLComponents(string: text), let host = parts.host, !host.isEmpty else {
            return nil
        }
        guard parts.scheme == "http" || parts.scheme == "https" else { return nil }
        parts.user = nil
        parts.password = nil
        parts.query = nil
        parts.fragment = nil
        var path = parts.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/v1") { path.removeLast(3) }
        parts.path = path
        return parts.string
    }
}

/// The person's choice of ears: the engine on this device, or a server they run.
public enum DictationEars: Codable, Sendable, Equatable {
    case device
    case server(DictationServer)
}

public extension DictationPreferences {
    private static let earsKey = "tailscode.dictation.ears"

    /// The ears a take uses. A stored choice that no longer decodes is this device, so a bad write
    /// can never take the microphone away.
    static var ears: DictationEars {
        get {
            guard let data = UserDefaults.standard.data(forKey: earsKey),
                let choice = try? JSONDecoder().decode(DictationEars.self, from: data)
            else { return .device }
            return choice
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            UserDefaults.standard.set(data, forKey: earsKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var server: DictationServer? {
        if case .server(let server) = ears { return server }
        return nil
    }
}

/// What a server heard, and how long it took to say it.
public struct DictationServerAnswer: Sendable, Equatable {
    public let text: String
    public let model: String
    public let milliseconds: Int

    public init(text: String, model: String, milliseconds: Int) {
        self.text = text
        self.model = model
        self.milliseconds = milliseconds
    }
}

public enum DictationServerError: Error, Sendable, Equatable, LocalizedError {
    case badAddress
    case noAnswer(String)
    case rejected(Int)
    case unreadable

    public var errorDescription: String? {
        switch self {
        case .badAddress: return Localized.text("That address is not a server.")
        case .noAnswer(let detail): return detail
        case .rejected(let code): return Localized.text("The server answered %d.", code)
        case .unreadable: return Localized.text("The server did not answer with a transcript.")
        }
    }
}

/// The settler a take asks when it ends: the whole take as one WAV, the words the chat already knows
/// as a hint, and the text the server heard. Implemented by the network client and, in tests, by a
/// script.
public protocol DictationRemoteSettling: Sendable {
    func settle(wav: Data, vocabulary: [String], language: String) async throws -> String
    /// Asked as a take begins, so a server that puts its model away when idle has it back in
    /// memory by the time the person stops.
    func wake() async
}

public extension DictationRemoteSettling {
    func wake() async {}
}

/// When each server last answered, so only one that has been quiet for a while is woken.
final class DictationServerAwake: @unchecked Sendable {
    static let shared = DictationServerAwake()
    static let quiet: TimeInterval = 120

    private let lock = NSLock()
    private var answered: [String: Date] = [:]

    func note(_ server: DictationServer, at now: Date = Date()) {
        lock.withLock { answered[server.address + "|" + server.model] = now }
    }

    func isAwake(_ server: DictationServer, at now: Date = Date()) -> Bool {
        guard let last = lock.withLock({ answered[server.address + "|" + server.model] }) else { return false }
        return now.timeIntervalSince(last) < Self.quiet
    }
}

/// An OpenAI-shaped `/v1/audio/transcriptions` client. The endpoint is the one every local server
/// speaks — vLLM, NeMo, whisper.cpp's server, faster-whisper — so the recipe does not depend on a
/// vendor.
public struct DictationServerClient: DictationRemoteSettling {
    public let server: DictationServer
    private let session: URLSession

    public init(server: DictationServer, session: URLSession = .shared) {
        self.server = server
        self.session = session
    }

    public func settle(wav: Data, vocabulary: [String], language: String) async throws -> String {
        let answer = try await send(
            wav: wav, vocabulary: vocabulary, language: language,
            timeout: DictationEarsRecognizer.remoteBudget)
        return answer.text
    }

    /// The clip Settings proves a server with: a second of a synthetic voice, never the person's.
    public func wake() async {
        guard !DictationServerAwake.shared.isAwake(server) else { return }
        _ = try? await send(
            wav: DictationProbeClip.wav, vocabulary: [], language: "en", timeout: Self.loadBudget)
    }

    /// How long a server may take to load its model before it counts as not answering.
    static let loadBudget: TimeInterval = 30

    /// The two or three letters every transcription server takes, from a tag such as `fi-FI`.
    static func languageCode(_ tag: String) -> String {
        String(tag.prefix { $0 != "-" && $0 != "_" }).lowercased()
    }

    /// One request. `timeout` is rounded up to whole seconds, because Foundation on Linux drops the
    /// fraction and a budget under a second would be none at all; what holds a take to its budget
    /// is `DictationEarsRecognizer`, which stops waiting by its own clock.
    func send(
        wav: Data, vocabulary: [String], language: String, timeout: TimeInterval
    ) async throws -> DictationServerAnswer {
        guard let url = server.transcriptionsURL else { throw DictationServerError.badAddress }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout.rounded(.up)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let boundary = "tailscode-\(UUID().uuidString)"
        request.setValue(
            "multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.body(
            boundary: boundary, wav: wav, model: server.model, vocabulary: vocabulary, language: language)
        let started = Date()
        let (data, response) = try await session.data(for: request)
        let milliseconds = Int(Date().timeIntervalSince(started) * 1000)
        guard let http = response as? HTTPURLResponse else { throw DictationServerError.unreadable }
        guard (200..<300).contains(http.statusCode) else {
            throw DictationServerError.rejected(http.statusCode)
        }
        guard let text = Self.text(in: data) else { throw DictationServerError.unreadable }
        DictationServerAwake.shared.note(server)
        return DictationServerAnswer(text: text, model: server.model, milliseconds: milliseconds)
    }

    /// The language is always said: whisper.cpp takes a take without one for English, and Finnish
    /// comes back as English nonsense.
    static func body(
        boundary: String, wav: Data, model: String, vocabulary: [String], language: String
    ) -> Data {
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append(value.data(using: .utf8)!)
            body.append("\r\n".data(using: .utf8)!)
        }
        if !model.isEmpty { field("model", model) }
        let code = languageCode(language)
        if !code.isEmpty { field("language", code) }
        field("response_format", "json")
        let hint = vocabulary.joined(separator: ", ")
        if !hint.isEmpty { field("prompt", String(hint.prefix(600))) }
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append(
            "Content-Disposition: form-data; name=\"file\"; filename=\"take.wav\"\r\n".data(
                using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(wav)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }

    /// `text` is the OpenAI shape; `transcription` is what a few local servers call it.
    static func text(in data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let text = object["text"] as? String { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let text = object["transcription"] as? String {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    /// The model a take is sent to: the first whose id or name says it transcribes, else the first
    /// listed. A server of many models lists its language models too, and those cannot hear.
    static func hearingModel(in data: Data) -> String? {
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let rows = object?["data"] as? [[String: Any]] ?? []
        let named = rows.first { row in
            DictationEarsFinder.transcribes([row["id"], row["name"]].compactMap { $0 as? String })
        }
        return named?["id"] as? String ?? models(in: data).first
    }

    /// The model names a server lists, in the order it lists them.
    static func models(in data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        if let rows = object["data"] as? [[String: Any]] {
            return rows.compactMap { $0["id"] as? String }
        }
        if let rows = object["models"] as? [[String: Any]] {
            return rows.compactMap { ($0["name"] as? String) ?? ($0["model"] as? String) }
        }
        return []
    }
}

/// Asks a typed address whether it transcribes, before the person commits a take to it: it reads
/// the models the server lists, takes the one that transcribes, and sends one short spoken clip
/// through the same route a take uses. A first answer that had to load the model is asked for again,
/// so the time reported is the one a take will see.
public enum DictationServerProbe {
    public static func run(
        _ raw: String, session: URLSession = .shared
    ) async throws -> (server: DictationServer, answer: DictationServerAnswer) {
        guard let address = DictationServer.normalise(raw) else {
            throw DictationServerError.badAddress
        }
        var server = DictationServer(address: address)
        if let url = server.modelsURL {
            var request = URLRequest(url: url)
            request.timeoutInterval = 4
            if let (data, response) = try? await session.data(for: request),
                let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                let model = DictationServerClient.hearingModel(in: data)
            {
                server.model = model
            }
        }
        let client = DictationServerClient(server: server, session: session)
        var answer = try await client.send(
            wav: DictationProbeClip.wav, vocabulary: [], language: "en",
            timeout: DictationServerClient.loadBudget)
        if TimeInterval(answer.milliseconds) / 1000 > DictationEarsRecognizer.remoteBudget {
            answer = try await client.send(
                wav: DictationProbeClip.wav, vocabulary: [], language: "en",
                timeout: DictationServerClient.loadBudget)
        }
        if server.model.isEmpty, !answer.model.isEmpty { server.model = answer.model }
        server.name = server.model.isEmpty ? (server.baseURL?.host ?? address) : server.model
        return (server, answer)
    }
}

/// A take's audio as a WAV a server can read: PCM16 little-endian mono, the rate the microphone
/// delivers it at.
public enum DictationWAV {
    public static func pcm16(_ pcm: Data, sampleRate: Int = 24_000) -> Data {
        var out = Data(capacity: pcm.count + 44)
        func append(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { out.append(contentsOf: $0) }
        }
        func append(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { out.append(contentsOf: $0) }
        }
        out.append("RIFF".data(using: .ascii)!)
        append(UInt32(36 + pcm.count))
        out.append("WAVE".data(using: .ascii)!)
        out.append("fmt ".data(using: .ascii)!)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        out.append("data".data(using: .ascii)!)
        append(UInt32(pcm.count))
        out.append(pcm)
        return out
    }
}
